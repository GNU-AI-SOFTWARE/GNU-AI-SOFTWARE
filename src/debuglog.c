/* SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
 */

/*
 * debuglog.c — Phase 9.4: structured debug logging implementation.
 *
 * Log line format (one line per entry, easy to grep/parse):
 *   2026-12-11T08:30:15Z [INFO ] [orchestrator] run submitted tenant_id=42 run_id=123
 *
 * Rotation: when the file exceeds max_size, rename to .1, .2, ...
 * keeping max_files old files.  Rotation is atomic (rename).
 */

#define _GNU_SOURCE
#define _POSIX_C_SOURCE 200809L

#include "debuglog.h"

#include <ctype.h>
#include <errno.h>
#include <pthread.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

static struct
  {
    FILE *file;
    /* Paths longer than 511 characters are SILENTLY TRUNCATED by the
     * snprintf in debuglog_init (documented in debuglog.h); rotation
     * then uses the truncated name.  Keep log paths short. */
    char path[512];
    debuglog_level_t min_level;
    size_t max_size;
    int max_files;
    bool to_stderr;
    pthread_mutex_t mutex;
    bool initialized;
  } log_state = { .mutex = PTHREAD_MUTEX_INITIALIZER };

static const char *level_names[] = { "DEBUG", "INFO", "WARN", "ERROR", "FATAL" };
static const char *level_colors[] = { "\033[36m", "\033[32m", "\033[33m", "\033[31m", "\033[1;31m" };
#define COLOR_RESET "\033[0m"

const char *
debuglog_level_str (debuglog_level_t level)
{
  if (level < DEBUGLOG_DEBUG || level > DEBUGLOG_FATAL)
    return "UNKNOWN";
  return level_names[level];
}

int
debuglog_init (const char *path, debuglog_level_t min_level,
               size_t max_size, int max_files, bool to_stderr)
{
  pthread_mutex_lock (&log_state.mutex);
  if (log_state.initialized)
    {
      pthread_mutex_unlock (&log_state.mutex);
      return -1;
    }

  log_state.min_level = min_level;
  log_state.max_size = max_size;
  log_state.max_files = max_files;
  log_state.to_stderr = to_stderr;

  if (path != NULL)
    {
      snprintf (log_state.path, sizeof log_state.path, "%s", path);
      /* 0600: logs may carry tokens/keys as key=value fields — they
         must not be world-readable.  fopen() would use 0666 & umask. */
      {
        int fd = open (path, O_WRONLY | O_CREAT | O_APPEND, 0600);
        if (fd < 0)
          {
            pthread_mutex_unlock (&log_state.mutex);
            return -1;
          }
        fchmod (fd, 0600);
        log_state.file = fdopen (fd, "a");
        if (log_state.file == NULL)
          {
            close (fd);
            pthread_mutex_unlock (&log_state.mutex);
            return -1;
          }
      }
      setvbuf (log_state.file, NULL, _IOLBF, 0);  /* line buffered */
    }

  log_state.initialized = true;
  pthread_mutex_unlock (&log_state.mutex);
  return 0;
}

void
debuglog_shutdown (void)
{
  pthread_mutex_lock (&log_state.mutex);
  if (log_state.file != NULL)
    {
      fclose (log_state.file);
      log_state.file = NULL;
    }
  log_state.initialized = false;
  pthread_mutex_unlock (&log_state.mutex);
}

void
debuglog_set_level (debuglog_level_t level)
{
  pthread_mutex_lock (&log_state.mutex);
  log_state.min_level = level;
  pthread_mutex_unlock (&log_state.mutex);
}

const char *
debuglog_path (void)
{
  return log_state.path[0] != '\0' ? log_state.path : NULL;
}

/* Rotate the log file if it exceeds max_size */
static void
rotate_if_needed (void)
{
  if (log_state.max_size == 0 || log_state.file == NULL)
    return;

  struct stat st;
  if (fstat (fileno (log_state.file), &st) != 0)
    return;
  if ((size_t) st.st_size < log_state.max_size)
    return;

  /* Keep the old FILE handle until the new one is open: if the reopen
   * below fails (permissions, full disk...), we fall back to the old
   * handle instead of leaving a NULL that the caller would dereference. */
  FILE *old = log_state.file;
  log_state.file = NULL;

  /* Shift old files: .N -> .N+1 */
  if (log_state.max_files > 0)
    {
      for (int i = log_state.max_files - 1; i >= 1; i--)
        {
          char oldp[600], newp[600];
          snprintf (oldp, sizeof oldp, "%s.%d", log_state.path, i);
          snprintf (newp, sizeof newp, "%s.%d", log_state.path, i + 1);
          rename (oldp, newp);
        }
      char first[600];
      snprintf (first, sizeof first, "%s.1", log_state.path);
      rename (log_state.path, first);
      /* No writes happen between the rename and the fclose below (the
       * caller holds the mutex), so the still-open old handle is safe. */
    }
  else
    {
      /* No limit: just truncate (close first so the old write offset
       * does not punch a NUL hole into the truncated file). */
      fclose (old);
      old = NULL;
      truncate (log_state.path, 0);
    }

  FILE *nf = fopen (log_state.path, "a");
  if (nf != NULL)
    {
      if (old != NULL)
        fclose (old);
      log_state.file = nf;
      setvbuf (log_state.file, NULL, _IOLBF, 0);
    }
  else if (old != NULL)
    /* Reopen failed: keep the OLD FILE handle (degraded mode) rather
     * than a NULL pointer. */
    log_state.file = old;
}

/* True when a log field name looks sensitive and its value must be
   redacted (tokens, keys, secrets, passwords, credentials...). */
static bool
field_is_sensitive (const char *key)
{
  static const char * const needles[] = {
    "token", "key", "secret", "password", "passwd", "credential",
    "auth", "cookie", "session", "api", NULL
  };
  if (key == NULL)
    return false;
  for (int i = 0; needles[i] != NULL; i++)
    {
      const char *p = key;
      const char *n = needles[i];
      while (*p && *n)
        {
          if (tolower ((unsigned char) *p) != tolower ((unsigned char) *n))
            break;
          p++;
          n++;
        }
      if (*n == '\0')
        return true;
    }
  return false;
}

void
debuglog (debuglog_level_t level, const char *component,
          const char *message, ...)
{
  /* Validate the level FIRST: level_names[]/level_colors[] are indexed by
   * it below, an out-of-range value would read out of bounds. */
  if (level < DEBUGLOG_DEBUG || level > DEBUGLOG_FATAL)
    level = DEBUGLOG_ERROR;

  pthread_mutex_lock (&log_state.mutex);

  /* Read min_level UNDER the mutex: debuglog_set_level() writes it
   * under the same mutex, so this check is race-free. */
  if (level < log_state.min_level)
    {
      pthread_mutex_unlock (&log_state.mutex);
      return;
    }

  /* Timestamp: ISO 8601 UTC */
  char ts[32];
  time_t now = time (NULL);
  struct tm tm_utc;
  gmtime_r (&now, &tm_utc);
  strftime (ts, sizeof ts, "%Y-%m-%dT%H:%M:%SZ", &tm_utc);

  /* Build the line: TS [LEVEL] [component] message key=value ... */
  char line[4096];
  int off = snprintf (line, sizeof line, "%s [%-5s] [%-16s] %s",
                       ts, level_names[level], component, message);

  /* Append key=value fields from varargs, redacting fields whose name
     looks sensitive (token/key/secret/password/credential/...) */
  va_list ap;
  va_start (ap, message);
  const char *key;
  while (off < (int) sizeof line - 64 && (key = va_arg (ap, const char *)) != NULL)
    {
      const char *val = va_arg (ap, const char *);
      if (val == NULL)
        val = "(null)";
      if (field_is_sensitive (key))
        val = "***REDACTED***";
      off += snprintf (line + off, sizeof line - off, " %s=%s", key, val);
    }
  va_end (ap);

  if (off < (int) sizeof line - 2)
    {
      line[off++] = '\n';
      line[off] = '\0';
    }
  else
    {
      line[sizeof line - 2] = '\n';
      line[sizeof line - 1] = '\0';
    }

  /* Write to file.  Recheck the handle AFTER rotation: if the reopen
   * inside rotate_if_needed() failed and there was no old handle to
   * fall back to, log_state.file is NULL and must not be dereferenced. */
  if (log_state.file != NULL)
    {
      rotate_if_needed ();
      if (log_state.file != NULL)
        {
          fputs (line, log_state.file);
          fflush (log_state.file);
        }
    }

  /* Write to stderr with colors */
  if (log_state.to_stderr)
    {
      fprintf (stderr, "%s%s%s [%-5s] [%-16s] %s%s",
               level_colors[level], ts, COLOR_RESET,
               level_names[level], component, message, COLOR_RESET);
      /* Append fields without colors */
      va_start (ap, message);
      while ((key = va_arg (ap, const char *)) != NULL)
        {
          const char *val = va_arg (ap, const char *);
          if (field_is_sensitive (key))
            val = "***REDACTED***";
          fprintf (stderr, " %s=%s", key, val ? val : "(null)");
        }
      va_end (ap);
      fputc ('\n', stderr);
      fflush (stderr);
    }

  pthread_mutex_unlock (&log_state.mutex);

  if (level == DEBUGLOG_FATAL)
    abort ();
}

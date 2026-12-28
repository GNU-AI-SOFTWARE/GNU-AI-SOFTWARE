;;; gnuai.scm — a Scheme (R7RS) client to script GNU AI.
;;;
;;; SPDX-License-Identifier: GPL-3.0-or-later
;;; SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
;;;
;;; ---------------------------------------------------------------------
;;;  DEVELOPER'S NOTE (Delannoy style, in English)
;;; ---------------------------------------------------------------------
;;;  Role of this file: the TRANSPORT LAYER of the example.  It hides
;;;  the file/pipe mechanics behind three tiny functions, so that the
;;;  rest of the program can speak pure Scheme:
;;;
;;;    (gnuai-open "/orchestrate")     ; or the verification binary
;;;    (gnuai 'status)                => "{\"run_id\": 0, ...}"
;;;    (gnuai '(spec "lisp"))           => "{\"command\": \"spec\", ...}"
;;;    (gnuai '(run #:instances 1 #:topologies ("2,4,1")
;;;                 #:input (0.5 0.3) #:aggregate 'mean))
;;;    (gnuai 'result)
;;;    (gnuai-close)
;;;
;;;  Protocol reminder (the whole point of GNU AI being scriptable):
;;;  ONE S-expression written on the node, ONE JSON line read back.
;;;  The node /orchestrate and the node /db both speak this line
;;;  protocol; the same engine also runs on plain standard streams as
;;;  the verification binary, which is what makes the test suite — and
;;;  this example — runnable on any POSIX host, without Hurd.
;;;
;;;  Two transports are supported:
;;;    - the mounted node (Hurd): TARGET is a path such as
;;;      "/orchestrate"; the file is opened read+write;
;;;    - the verification binary (any POSIX host): TARGET is an
;;;      executable path, optionally followed by arguments; a
;;;      persistent bidirectional pipe is opened instead.
;;;
;;;  Important detail: the pipe is switched to LINE buffering
;;;  (setvbuf 'line) so that each written line is flushed immediately
;;;  and each answer line can be read right away — without this, the
;;;  reader would block on a full buffer and the conversation would
;;;  deadlock.
;;; ---------------------------------------------------------------------

(define-module (gnuai)
  #:use-module (ice-9 popen)
  #:use-module (ice-9 rdelim)
  #:use-module (ice-9 format)
  #:export (gnuai-open gnuai-close gnuai gnuai-json-ref))

(define *gnuai-port* #f)               ; the transport port, or #f
(define *gnuai-node-mode* #f)          ; #t = mounted node, #f = pipe

;; ---------------------------------------------------------------------
;; gnuai-open — open the transport described by TARGET.
;; A target that is executable (access? X_OK) or that contains a
;; space (a command with arguments) is run as a persistent subprocess;
;; anything else is treated as a mounted node path.
;; ---------------------------------------------------------------------
(define (gnuai-open target)
  (close-port-if-open)
  (if (or (access? target X_OK)
          (string-any #\space target))
      (begin
        ;; The PROGRAM (first word of the command line) must exist and be
        ;; executable, otherwise the pipe just delivers EOF and every
        ;; answer would read as {"invalid": "eof"} with no hint why.
        (let ((prog (if (string-any #\space target)
                        (car (string-split target #\space))
                        target)))
          (unless (and (file-exists? prog) (access? prog X_OK))
            (error "gnuai-open: program not found or not executable: " prog)))
        (set! *gnuai-port* (open-input-output-pipe target))
        (set! *gnuai-node-mode* #f))
      (begin
        (set! *gnuai-port* (open-file target "r+"))
        (set! *gnuai-node-mode* #t)))
  (setvbuf *gnuai-port* 'line)          ; one line written = one line read
  *gnuai-port*)

;; Close the transport if it is still open; never raise if the
;; other end already went away (hence the catch).
(define (close-port-if-open)
  (when *gnuai-port*
    (catch #t
      (lambda () (close-port *gnuai-port*))
      (lambda args #f)))
  (set! *gnuai-port* #f))

(define (gnuai-close)
  (close-port-if-open))

;; ---------------------------------------------------------------------
;; gnuai — send ONE form, read ONE JSON answer line.
;; A bare symbol such as 'status is sent as the list (status), because
;; the node protocol expects a parenthesized command.  The form is
;; serialized with ~s (write), which produces standard R7RS syntax:
;; keywords print as #:name, lists as (a b c), strings quoted — all
;; of which the C reader (src/scheme.c) understands.
;; ---------------------------------------------------------------------
(define (gnuai form)
  (unless *gnuai-port*
    (error "gnuai: transport not open — call (gnuai-open \"/orchestrate\") first"))
  (let ((line (format #f "~s" (if (symbol? form) (list form) form))))
    (display line *gnuai-port*)
    (newline *gnuai-port*)
    (force-output *gnuai-port*)         ; push the line NOW
    (if (not *gnuai-node-mode*)
        ;; pipe transport: read-line blocks until the answer arrives
        (let ((resp (read-line *gnuai-port*)))
          (if (eof-object? resp)
              ;; the subprocess died without answering: on GNU/Hurd the
              ;; translator refuses to run as a plain pipe ("Must be
              ;; started as a translator") — mount it with settrans and
              ;; use the node path (e.g. /orchestrate) instead.
              (error "gnuai: EOF from the pipe — the translator did not answer."
                     " On GNU/Hurd start it with settrans and use the node path"
                     " (e.g. /orchestrate) as target")
              resp))
        ;; mounted node (Hurd): a read on the node returns EOF while the
        ;; translator has not produced its answer yet — it does NOT
        ;; block.  So: rewind to the start of the node and poll until a
        ;; JSON line shows up (bounded: 400 tries * 25 ms = 10 s max).
        (let loop ((tries 0))
          (seek *gnuai-port* 0 SEEK_SET)
          (let ((resp (read-line *gnuai-port*)))
            (cond ((not (eof-object? resp)) resp)
                  ((>= tries 400) "{\"invalid\": \"eof\"}")
                  (else (usleep 25000) (loop (+ tries 1)))))))))

;; ---------------------------------------------------------------------
;; gnuai-json-ref — small helper to fish one "key": out of a JSON line
;; with plain string search (no full JSON parser needed for a demo).
;; Returns the raw value text, or #f when the key is absent.
;; ---------------------------------------------------------------------
(define (gnuai-json-ref line key)
  (let* ((pat (string-append "\"" key "\""))
         (i (string-contains line pat)))
    (if (not i)
        #f
        (let ((rest (substring line (+ i (string-length pat)))))
          (let ((j (string-contains rest ":")))
            (if (not j)
                #f
                (let ((v (substring rest (+ j 1))))
                  (let ((k (string-index v (lambda (c) (memq c '(#\space #\, #\}))))))
                    (if k (substring v 0 k) v)))))))))

;;; train-h2o.scm — train GNU AI on HuggingFace chemistry data + a
;;; dedicated H2O -> H2 (water electrolysis) knowledge set, then ask it
;;; to write the conversion of H2O into hydrogen.
;;;
;;; SPDX-License-Identifier: GPL-3.0-or-later
;;; SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
;;;
;;; ---------------------------------------------------------------------
;;;  DEVELOPER'S NOTE (Delannoy style, in English)
;;; ---------------------------------------------------------------------
;;;  Role of this file: a COMPLETE training scenario written in Scheme
;;;  (R7RS), in three acts.
;;;
;;;    ACT I — DATA.  Two HuggingFace-flavoured sources are prepared:
;;;      1. Bocklitz-Lab/ChemQuests (qa.jsonl, 952 chemistry Q&A pairs
;;;         from 151 publications) downloaded from huggingface.co and
;;;         parsed IN PURE SCHEME (jsonl-field below);
;;;      2. a small dedicated knowledge set about the molecular
;;;         conversion of water into hydrogen (2 H2O -> 2 H2 + O2,
;;;         electrolysis, cathode/anode, energy balance) written as an
;;;         association list right here in the script.
;;;    Both are emitted as NDJSON {"source_url","content","checksum"}
;;;    with the "human: ...\ngpt: ..." conversation format that
;;;    train-from-db.py turns into (input,output) training pairs.
;;;
;;;    ACT II — INGEST + TRAIN.  The NDJSON is loaded into PostgreSQL
;;;    (/db, table training_data) with COPY, then a .nn model is
;;;    trained from the freshest records (train-from-db.py).
;;;
;;;    ACT III — INFERENCE.  The prompt "convert H2O into hydrogen:
;;;    give the balanced chemical equation" is vectorized and
;;;    submitted as a Scheme S-expression; the answer is read back.
;;;
;;;  Only three shell tools are delegated (curl, psql, python3) because
;;;  they need the network / the database / the trainer; everything
;;;  else — parsing, formatting, vectorizing, orchestrating — is
;;;  plain Scheme.
;;;
;;;  Usage:
;;;    guile -L ../hello-python train-h2o.scm -- <orchestrator-binary> [--train] [model.nn]
;;; ---------------------------------------------------------------------

(use-modules (gnuai)
             (ice-9 format)
             (ice-9 rdelim)
             (ice-9 popen)
             (ice-9 string-fun)
             (rnrs bytevectors)
             (rnrs io ports)
             (srfi srfi-1))

;; ---------------------------------------------------------------------
;; Sources and targets
;; ---------------------------------------------------------------------
(define script-path (car (command-line)))
(define here (if (string-prefix? "/" script-path)
                 (dirname script-path)
                 (string-append (getcwd) "/" (dirname script-path))))
(define work (string-append (or (getenv "WORK") "/tmp/h2o-work")))
(define chemquests-url
  "https://huggingface.co/datasets/Bocklitz-Lab/ChemQuests/resolve/main/qa.jsonl")
(define chemquests-raw (string-append work "/chemquests-qa.jsonl"))
(define ndjson-out    (string-append work "/h2o.ndjson"))
(define tsv-out       (string-append work "/h2o.tsv"))
(define model-out     (string-append work "/model-h2o.nn"))
;; The database connection comes ONLY from the DB_CONNINFO environment
;; variable — there is NO default credential.  A password=... keyword
;; inside DB_CONNINFO (or the DB_PASSWORD env var) is moved to the
;; PGPASSWORD environment variable of psql, so no credential ever
;; appears in psql's argv (/proc/<pid>/cmdline is world-readable).
(define db-conninfo-raw (getenv "DB_CONNINFO"))
(define db-password #f)
(define db-conninfo #f)
(if db-conninfo-raw
    (let ((toks (string-split db-conninfo-raw #\space)))
      (let ((pw (filter (lambda (t) (string-prefix? "password=" t)) toks)))
        (set! db-password
              (or (getenv "DB_PASSWORD")
                  (and (pair? pw) (substring (car pw) (string-length "password="))))))
      (set! db-conninfo
            (string-join (filter (lambda (t) (not (string-prefix? "password=" t)))
                                 toks)
                         " "))))
;; sh-quote — single-quote a string for a shell command line.
(define (sh-quote s)
  (string-append "'" (string-replace-substring s "'" "'\\''") "'"))
;; first-existing-file — first candidate path that exists, or #f.
(define (first-existing-file cands)
  (let loop ((cs cands))
    (cond ((null? cs) #f)
          ((file-exists? (car cs)) (car cs))
          (else (loop (cdr cs))))))

;; The trainer script lives in the inference-translator repo.  Its path
;; depends on where examples/ was deployed: inside the GNU-AI checkout
;; it is ../../../inference-translator, but a standalone copy of
;; examples/ (e.g. /root/exemples on the Hurd VM) needs another guess.
;; TRAINER env var wins, then the candidates below, then the in-tree
;; default (so the error message stays meaningful).
(define trainer
  (or (getenv "TRAINER")
      (first-existing-file
       (list (string-append here "/../../../inference-translator/scripts/train-from-db.py")
             (string-append here "/../../inference-translator/scripts/train-from-db.py")
             "/root/inference-translator/scripts/train-from-db.py"
             "/usr/local/share/gnu-ai/inference-translator/scripts/train-from-db.py"))
      (string-append here "/../../../inference-translator/scripts/train-from-db.py")))

(define args (cdr (member "--" (command-line))))
(define (arg flag) (and (member flag args) #t))
;; The model file, if any, is the argument ending in ".nn".
(define model (find (lambda (a) (string-suffix? ".nn" a)) args))
;; The target is the WHOLE command line after "--" (minus the script's
;; own --train flag and the model): the verification binary may need its
;; own options (--instances dir:/tmp/w --storage mem ...).
(define target
  (let ((cmd (string-join
              (filter (lambda (a)
                        (not (or (string=? a "--train")
                                 (and model (string=? a model)))))
                      args)
              " ")))
    (if (string-null? cmd) "/orchestrate" cmd)))

;; ---------------------------------------------------------------------
;; ACT I.1 — the dedicated H2O -> H2 knowledge set (pure Scheme data).
;; Each pair is (question . answer); the balanced equation is
;; 2 H2O(l) -> 2 H2(g) + O2(g)  (water electrolysis).
;; ---------------------------------------------------------------------
(define h2o-pairs
  '(("How do you convert water H2O into hydrogen H2?"
     . "By electrolysis of water: 2 H2O -> 2 H2 + O2. An electric current splits liquid water into hydrogen gas at the cathode and oxygen gas at the anode.")
    ("What is the balanced chemical equation for the conversion of H2O into hydrogen?"
     . "2 H2O(l) -> 2 H2(g) + O2(g). Two water molecules give two hydrogen molecules and one oxygen molecule.")
    ("What are the products of water electrolysis?"
     . "Hydrogen gas H2 at the cathode (negative electrode) and oxygen gas O2 at the anode (positive electrode); overall 2 H2O -> 2 H2 + O2.")
    ("At which electrode is hydrogen produced during electrolysis of water?"
     . "At the cathode, where reduction occurs: 2 H2O + 2 e- -> H2 + 2 OH- (alkaline) or 2 H+ + 2 e- -> H2 (acidic).")
    ("Why is water electrolysis a way to store energy as hydrogen?"
     . "Electricity drives the endergonic splitting 2 H2O -> 2 H2 + O2; the hydrogen can be burned or used in a fuel cell later, releasing the stored energy.")
    ("How much hydrogen is produced from 2 moles of water by electrolysis?"
     . "2 moles of H2 (and 1 mole of O2), according to 2 H2O -> 2 H2 + O2.")))

;; ---------------------------------------------------------------------
;; jsonl-field — minimal JSONL reader in pure Scheme: extracts the string
;; value of KEY from one {"key": "value", ...} line, handling the
;; escapes \" \\ \n \t \r.  Enough for ChemQuests qa.jsonl.
;; ---------------------------------------------------------------------
(define (jsonl-field line key)
  (let* ((pat (string-append "\"" key "\""))
         (i (string-contains line pat)))
    (if (not i)
        #f
        (let ((rest (substring line (+ i (string-length pat)))))
          (let ((j (string-index rest #\:)))
            (if (not j)
                #f
                (let ((v (substring rest (+ j 1))))
                  (let ((q (string-index v #\")))
                    (if (not q)
                        #f
                        (json-string-at v (+ q 1)))))))))))

;; Parse a JSON string whose opening quote is before index K in V.
(define (json-string-at v k)
  (let loop ((k k) (acc '()))
    (if (>= k (string-length v))
        #f
        (let ((c (string-ref v k)))
          (cond ((char=? c #\") (list->string (reverse acc)))
                ((char=? c #\\)
                 (if (>= (+ k 1) (string-length v))
                     #f
                     (let ((n (string-ref v (+ k 1))))
                       (loop (+ k 2)
                             (cons (case n
                                     ((#\") n)
                                     ((#\\) #\\)
                                     ((#\/) #\/)
                                     ((#\n #\newline) #\newline)
                                     ((#\t #\tab) #\tab)
                                     ((#\r #\return) #\return)
                                     (else n))
                                   acc)))))
                (else (loop (+ k 1) (cons c acc))))))))

;; ---------------------------------------------------------------------
;; sha256-hex — SHA-256 of a string, via the sha256sum tool.
;; ---------------------------------------------------------------------
(define (sha256-hex str)
  ;; mktemp (not a fixed "sha.tmp"): the name is unpredictable and the
  ;; file is created 0600, so no other local user can pre-create or
  ;; read it (predictable /tmp names are a symlink/race hazard).
  (let* ((mp (open-input-pipe (string-append "mktemp " (sh-quote work) "/sha.XXXXXX")))
         (tmp (string-trim-right (read-line mp))))
    (close-input-port mp)
    (call-with-output-file tmp
      (lambda (o) (display str o)))
    (let ((p (open-input-pipe (string-append "sha256sum " (sh-quote tmp)))))
      (let ((out (read-line p)))
        (close-input-port p)
        (delete-file tmp)
        (substring out 0 64)))))

;; ---------------------------------------------------------------------
;; emit-ndjson — write one NDJSON record in the /db training format.
;; ---------------------------------------------------------------------
(define (emit-ndjson port source-url content)
  (let ((esc (string-replace-substring
              (string-replace-substring
               (string-replace-substring
                (string-replace-substring content "\\" "\\\\")
                "\n" "\\n")
               "\r" "\\r")
              "\t" "\\t")))
    (format port "{\"source_url\": \"~a\", \"content\": \"~a\", \"checksum\": \"~a\"}~%"
            source-url esc (sha256-hex content))))

;; Convert the ChemQuests QA lines into human:/gpt: conversations.
(define (split-records raw)
  ;; Split on the "\n{" record boundary only; raw newlines INSIDE a
  ;; JSON string stay in the record and json-string-at accepts them.
  (let loop ((rest raw) (acc '()))
    (let ((i (string-contains rest "\n{")))
      (if (not i)
          (reverse (cons rest acc))
          (loop (substring rest (+ i 2))
                (cons (substring rest 0 (+ i 1)) acc))))))

(define (chemquests->ndjson)
  ;; The qa.jsonl records may span several physical lines (raw newlines
  ;; inside the JSON strings): read the whole file, split on "\n{".
  (let* ((raw (call-with-input-file chemquests-raw get-string-all))
         (records (split-records raw)))
    (call-with-output-file ndjson-out
      (lambda (out)
        (set-port-encoding! out "UTF-8")
        (let loop ((recs records) (n 0))
          (if (null? recs)
              n
              (let* ((rec (car recs))
                     (q (jsonl-field rec "question"))
                     (a (jsonl-field rec "content")))
                (if (and q a (> (string-length rec) 1))
                    (begin
                      (emit-ndjson out
                                   (string-append chemquests-url "#" (number->string n))
                                   (string-append "human: " q "\ngpt: " a))
                      (loop (cdr recs) (+ n 1)))
                    (loop (cdr recs) n)))))))))

;; Append the dedicated H2O -> H2 pairs to the NDJSON file.
(define (h2o->ndjson)
  (let ((out (open-file ndjson-out "a")))
    (set-port-encoding! out "UTF-8")
    (let loop ((pairs h2o-pairs) (n 0))
      (if (null? pairs)
          (begin (close-output-port out) n)
          (begin
            (emit-ndjson out
                         (string-append "hf://local/h2o-electrolysis#" (number->string n))
                         (string-append "human: " (car (car pairs))
                                        "\ngpt: " (cdr (car pairs))))
            (loop (cdr pairs) (+ n 1)))))))

;; ---------------------------------------------------------------------
;; ACT II — ingest into PostgreSQL (/db) and train.
;; NDJSON -> TSV (tab-separated, escaped) -> COPY into training_data.
;; ---------------------------------------------------------------------
(define (ndjson->tsv)
  (call-with-input-file ndjson-out
    (lambda (in)
      (call-with-output-file tsv-out
        (lambda (out)
          (let loop ((n 0))
            (let ((line (read-line in)))
              (if (eof-object? line)
                  n
                  (let* ((url (jsonl-field line "source_url"))
                         (content (jsonl-field line "content"))
                         (ck (jsonl-field line "checksum")))
                    (format out "~a\t~a\t~a~%"
                            (string-replace-substring url "\t" "\\t")
                            (string-replace-substring
                             (string-replace-substring
                              (string-replace-substring
                               (string-replace-substring content "\\" "\\\\")
                               "\t" "\\t")
                              "\n" "\\n")
                             "\r" "\\r")
                            ck)
                    (loop (+ n 1)))))))))))

(define (ingest-and-train epochs)
  (unless db-conninfo
    (format #t "[db] ERROR: DB_CONNINFO is not set — no default credential is used.~%")
    (format #t "[db] export DB_CONNINFO='dbname=gnuai host=127.0.0.1 user=gnuai'~%")
    (format #t "[db] and the password via DB_PASSWORD or a password= keyword~%")
    (format #t "[db] (it is passed to psql through PGPASSWORD, never argv)~%")
    (exit 1))
  (if db-password
      (setenv "PGPASSWORD" db-password))
  (format #t "[db] ingesting ~a into training_data via COPY...~%" tsv-out)
  (let ((rc (system* "psql" db-conninfo "-c"
                      (string-append "COPY training_data (source_url, content, checksum) FROM '"
                                     tsv-out "' WITH (FORMAT text);"))))
    (format #t "[db] COPY rc=~a~%" rc))
  ;; export the freshest records as a cache so the trainer sees the
  ;; rows we just ingested (they have the highest ids)
  (let ((cache (string-append work "/cache.ndjson")))
    (with-output-to-file cache
      (lambda ()
        (system* "psql" db-conninfo "-tA" "-c"
                 "select row_to_json(t) from training_data t order by id desc limit 50000")))
    (format #t "[train] ~a epochs -> ~a (trainer: ~a)~%" epochs model-out trainer)
    (let ((rc (system* "python3" trainer "--cache" cache
                        "--topology" "10,20,5" "--epochs" (number->string epochs)
                        "--out" model-out)))
      (format #t "[train] trainer rc=~a~%" rc)
      (unless (file-exists? model-out)
        (format #t "[train] ERROR: ~a was NOT created — check that the trainer exists and runs~%"
                model-out)))))

;; ---------------------------------------------------------------------
;; ACT III — inference: ask GNU AI for the H2O -> H2 conversion.
;; ---------------------------------------------------------------------
(define prompt "convert H2O into hydrogen: give the balanced chemical equation and the products")
(define topology '("10,20,5"))
(define n-in 10)

(define (text->vec text n)
  (let ((buckets (make-vector 256 0))
        (data (string->utf8 text)))
    (let ((total (bytevector-length data)))
      (if (zero? total)
          (make-list n 0.0)
          (begin
            (do ((i 0 (+ i 1))) ((>= i total))
              (let ((b (bytevector-u8-ref data i)))
                (vector-set! buckets b (+ 1 (vector-ref buckets b)))))
            (map (lambda (i)
                   (let ((lo (quotient (* i 256) n))
                         (hi (min (quotient (* (+ i 1) 256) n) 256)))
                     (/ (let loop ((b lo) (s 0))
                          (if (>= b hi) s
                              (loop (+ b 1) (+ s (vector-ref buckets b)))))
                        total)))
                 (iota n)))))))

;; ---------------------------------------------------------------------
;; http-get — portable download: curl when available, wget otherwise
;; (the Hurd CI image ships wget but not curl).
;; ---------------------------------------------------------------------
(define (http-get url dest)
  (if (which "curl")
      (system* "curl" "-sL" "--max-time" "120" "-o" dest url)
      (system* "wget" "-q" "--timeout=120" "-O" dest url)))

;; which — is TOOL on the PATH? (tiny helper, avoids a find-files call)
(define (which tool)
  (let ((path (or (getenv "PATH") "/usr/bin:/bin")))
    (let loop ((dirs (string-split path #\:)))
      (and (pair? dirs)
           (let ((cand (string-append (car dirs) "/" tool)))
             (if (access? cand X_OK) cand (loop (cdr dirs))))))))

(define (main)
  (system* "mkdir" "-p" work)

  ;; ACT I — data (skip the download when the raw file is already there)
  (if (file-exists? chemquests-raw)
      (format #t "[data] ChemQuests already downloaded: ~a~%" chemquests-raw)
      (begin
        (format #t "[data] downloading ~a~%" chemquests-url)
        (http-get chemquests-url chemquests-raw)))
  (let ((n (chemquests->ndjson)))
    (format #t "[data] ~a chemistry QA pairs from HuggingFace ChemQuests~%" n))
  (let ((n (h2o->ndjson)))
    (format #t "[data] ~a dedicated H2O->H2 pairs added~%" n))

  ;; ACT II — ingest + train (needs PostgreSQL; --train forces it,
  ;; otherwise a ready model is reused)
  (if (and (not (arg "--train")) (file-exists? model-out))
      (format #t "[train] model already present: ~a — skipping~%" model-out)
      (begin
        (ndjson->tsv)
        (ingest-and-train 20)))

  ;; ACT III — run the question through GNU AI
  (gnuai-open target)
  (format #t "[1] status : ~a~%" (gnuai 'status))
  (let* ((vec (map exact->inexact (text->vec prompt n-in)))
         (run-form `(run #:instances 1 #:topologies ,topology
                         #:input ,vec #:aggregate mean)))
    (format #t "[2] prompt : \"~a\"~%    vector : ~a~%" prompt vec)
    (format #t "    run submitted: ~a~%" (gnuai run-form))
    (let ((res (gnuai 'result)))
      (format #t "[3] run result: ~a~%" res)))
  (gnuai-close))

(main)

;;; train-hf.scm — Lisp port (Scheme R7RS) of train-hf.sh :
;;; train a GNU AI model (.nn) on SEVERAL HuggingFace sources,
;;; then load it on /llm1.
;;;
;;; SPDX-License-Identifier: GPL-3.0-or-later
;;; SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
;;;
;;;   1. Python code      : hf://datasets/iamtarun/python_code_instructions_18k_alpaca
;;;   2. general English  : hf://datasets/llamafactory/tiny-supervised-dataset
;;;   3. french           : hf://datasets/kloodia/alpaca_french
;;;
;;; Each source is downloaded as NDJSON (source_url/content/checksum),
;;; ingested into /db (table training_data, deduplicated by SHA-256), then
;;; a single model is trained on the merged set.
;;;
;;; Usage (host with PostgreSQL GNU AI available) :
;;;   guile train-hf.scm                     # 3 sources, 100 epochs
;;;   WORK=/tmp/w EPOCHS=300 MODEL_OUT=/tmp/m.nn guile train-hf.scm
;;;
;;; Reuses scripts/train-from-hf.sh (download-python / download /
;;; download-fr / ingest / train / load) — see its header for details.
;;; ---------------------------------------------------------------------

(use-modules (ice-9 format)
             (ice-9 rdelim)
             (ice-9 popen)
             (rnrs io ports)
             (srfi srfi-1))

(define script-path (car (command-line)))
(define here (if (string-prefix? "/" script-path)
                 (dirname script-path)
                 (string-append (getcwd) "/" (dirname script-path))))
(define train-from-hf (string-append here "/../../scripts/train-from-hf.sh"))

(define work     (or (getenv "WORK") (string-append "/tmp/train-hf-" (number->string (getpid)))))
(define model-out (or (getenv "MODEL_OUT") (string-append here "/model-hello-python.nn")))
(define epochs   (or (and=> (getenv "EPOCHS") string->number) 100))
(define sample   (or (and=> (getenv "SAMPLE") string->number) 3000))

(define (say . args) (apply format #t args) (newline))

;; run-step — calls train-from-hf.sh ; returns #t if the command succeeds.
(define (run-step . args)
  (let ((rc (apply system* "sh" train-from-hf args)))
    (zero? rc)))

;; count-lines — number of lines in a file (0 if it does not exist).
(define (count-lines file)
  (if (file-exists? file)
      (call-with-input-file file
        (lambda (p)
          (let loop ((n 0))
            (if (eof-object? (read-line p)) n (loop (+ n 1))))))
      0))

;; download-if-missing — download an NDJSON source if missing.
(define (download-if-missing file . step-args)
  (cond ((and (file-exists? file) (positive? (stat:size (stat file))))
         (say "  déjà présent: ~a" file))
        (else
         (or (apply run-step step-args)
             (say "  (source ignorée)")))))

(define (main)
  (unless (file-exists? train-from-hf)
    (say "train-from-hf.sh introuvable: ~a" train-from-hf)
    (exit 1))
  (unless (file-exists? work) (mkdir work))
  (say "répertoire de travail : ~a" work)

  ;; --- 1. Three different HuggingFace sources -----------------------------
  (say "[1/4] source python  : iamtarun/python_code_instructions_18k_alpaca")
  (download-if-missing (string-append work "/python.ndjson")
                       "download-python" (string-append work "/python.ndjson")
                       (number->string sample))
  (say "[2/4] source général  : llamafactory/tiny-supervised-dataset")
  (download-if-missing (string-append work "/general.ndjson")
                       "download" "llamafactory/tiny-supervised-dataset" "train.json"
                       (string-append work "/general.ndjson"))
  (say "[3/4] source français : kloodia/alpaca_french")
  (download-if-missing (string-append work "/french.ndjson")
                       "download-fr" (string-append work "/french.ndjson"))

  ;; --- 2. Merge + ingestion into /db --------------------------------------
  (let* ((all (string-append work "/all.ndjson"))
         (files (filter file-exists?
                        (list (string-append work "/python.ndjson")
                              (string-append work "/general.ndjson")
                              (string-append work "/french.ndjson")))))
    (call-with-output-file all
      (lambda (out)
        (for-each (lambda (f)
                    (call-with-input-file f
                      (lambda (in) (display (get-string-all in) out))))
                  files)))
    (let ((n (count-lines all)))
      (say "[4/4] ~a paires fusionnées -> ingestion /db + entraînement (~a epochs)" n epochs)
      (if (> n 0)
          (begin
            (run-step "ingest" all)
            (run-step "train" "--epochs" (number->string epochs) "--out" model-out)
            (if (file-exists? model-out)
                (begin
                  (say "modèle produit : ~a (~a octets)" model-out (stat:size (stat model-out)))
                  (say "chargement sur /llm1 : sh ~a load ~a" train-from-hf model-out))
                (begin
                  (say "AUCUN modèle produit — voir ci-dessus")
                  (exit 1))))
          (begin
            (say "aucune donnée téléchargée — abandon")
            (exit 1))))))

(main)

;;; train-hf.scm — port Lisp (Scheme R7RS) de train-hf.sh :
;;; entraîne un modèle GNU AI (.nn) sur PLUSIEURS sources HuggingFace,
;;; puis le charge sur /llm1.
;;;
;;; SPDX-License-Identifier: GPL-3.0-or-later
;;; SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
;;;
;;;   1. code Python      : hf://datasets/iamtarun/python_code_instructions_18k_alpaca
;;;   2. général anglais  : hf://datasets/llamafactory/tiny-supervised-dataset
;;;   3. français         : hf://datasets/kloodia/alpaca_french
;;;
;;; Chaque source est téléchargée en NDJSON (source_url/content/checksum),
;;; ingérée dans /db (table training_data, dédupliquée par SHA-256), puis
;;; un seul modèle est entraîné sur l'ensemble fusionné.
;;;
;;; Usage (hôte avec PostgreSQL GNU AI disponible) :
;;;   guile train-hf.scm                     # 3 sources, 100 epochs
;;;   WORK=/tmp/w EPOCHS=300 MODEL_OUT=/tmp/m.nn guile train-hf.scm
;;;
;;; Reprend scripts/train-from-hf.sh (download-python / download /
;;; download-fr / ingest / train / load) — voir son en-tête pour le détail.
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

;; run-step — appelle train-from-hf.sh ; rend #t si la commande réussit.
(define (run-step . args)
  (let ((rc (apply system* "sh" train-from-hf args)))
    (zero? rc)))

;; count-lines — nombre de lignes d'un fichier (0 s'il n'existe pas).
(define (count-lines file)
  (if (file-exists? file)
      (call-with-input-file file
        (lambda (p)
          (let loop ((n 0))
            (if (eof-object? (read-line p)) n (loop (+ n 1))))))
      0))

;; download-if-missing — télécharge une source NDJSON si absente.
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

  ;; --- 1. Trois sources HuggingFace différentes --------------------------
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

  ;; --- 2. Fusion + ingestion dans /db ------------------------------------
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

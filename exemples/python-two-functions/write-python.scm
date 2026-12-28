;;; write-python.scm — train GNU AI on HuggingFace sources, then ask
;;; it to write a Python script with two functions called in main().
;;;
;;; SPDX-License-Identifier: GPL-3.0-or-later
;;; SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
;;;
;;; ---------------------------------------------------------------------
;;;  DEVELOPER'S NOTE (Delannoy style, in English)
;;; ---------------------------------------------------------------------
;;;  Role of this file: a COMPLETE Scheme scenario in two acts.
;;;
;;;    ACT I — TRAINING.  GNU AI is trained from several HuggingFace
;;;    datasets (Python code, general English, French), exactly like
;;;    exemples/hello-python/train-hf.sh does in shell — but here the
;;;    whole orchestration is written in Scheme: for-each over the
;;;    source list, system* to call the download/ingest/train steps,
;;;    and a condition (file-exists? model) to skip training when a
;;;    model is already there.
;;;
;;;    ACT II — INFERENCE.  The transport is opened with gnuai-open,
;;;    the prompt "write a python script with two functions called in
;;;    main()" is vectorized (same byte-histogram as prompt2vec.py),
;;;    submitted as (run ...), and the answer is read with (result).
;;;
;;;  Protocol reminder: ONE S-expression on the node, ONE JSON line
;;;  back.  The training steps are ordinary shell commands because
;;;  they need PostgreSQL (/db); the inference part is pure Scheme.
;;;
;;;  Usage:
;;;    guile -L ../hello-python write-python.scm -- /path/orchestrator-translator [--train] [model.nn]
;;;    guile -L ../hello-python write-python.scm -- /orchestrate [--train] [model.nn]   ; on Hurd
;;; ---------------------------------------------------------------------

(use-modules (gnuai)                    ; client module from hello-python/
             (ice-9 format)
             (ice-9 rdelim)
             (rnrs bytevectors))

;; ---------------------------------------------------------------------
;; Command line, after "--":
;;   target   : verification binary (with args) or mounted node path
;;   --train  : force the HuggingFace training phase
;;   model.nn : optional trained model (loaded on /llm1 in node mode)
;; ---------------------------------------------------------------------
(define args (cdr (member "--" (command-line))))
(define (arg flag) (and (member flag args) #t))
(define positional (filter (lambda (a) (not (string-prefix? "--" a))) args))
(define target (if (pair? positional) (car positional) "/orchestrate"))
(define model  (if (pair? (cdr positional)) (cadr positional) #f))
(define do-train (arg "--train"))

(define here (dirname (car (command-line))))
(define train-from-hf (string-append here "/../hello-python/train-hf.sh"))
(define model-out (string-append here "/model-python-two-functions.nn"))

;; The three HuggingFace sources, as (label . download-args) pairs.
;; The download/ingest/train steps are delegated to train-from-hf.sh
;; (they need the /db PostgreSQL backend); Scheme drives the order.
(define hf-sources
  '(("python (iamtarun/python_code_instructions_18k_alpaca)" . "download-python")
    ("general (llamafactory/tiny-supervised-dataset)"       . "download")
    ("french (kloodia/alpaca_french)"                        . "download-fr")))

;; The prompt we want GNU AI to answer: a Python script that defines
;; two functions and calls both of them inside main().
(define prompt
  "write a python script that defines two functions and calls them in main()")
(define topology '("10,20,5"))
(define n-in 10)

;; ---------------------------------------------------------------------
;; text->vec — prompt to input vector: normalized byte histogram,
;; identical to prompt2vec.py / make-training-cache.py.
;; ---------------------------------------------------------------------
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
;; ACT I — train on the HuggingFace sources (skipped when a model file
;; already exists and --train was not given).
;; ---------------------------------------------------------------------
(define (train-from-huggingface)
  (cond ((and (not do-train) (file-exists? model-out))
         (format #t "[train] model already present: ~a — skipping~%" model-out)
         model-out)
        (else
         (format #t "[train] HuggingFace sources:~%")
         (for-each (lambda (src)
                     (format #t "  - ~a~%" (car src)))
                   hf-sources)
         (format #t "[train] running: sh ~a (download+ingest+train, needs /db)~%"
                 train-from-hf)
         (let ((rc (system* "sh" train-from-hf)))
           (if (and (zero? rc) (file-exists? model-out))
               (begin
                 (format #t "[train] model trained: ~a~%" model-out)
                 model-out)
               (begin
                 (format #t "[train] training unavailable here (rc=~a) — continuing untrained~%" rc)
                 #f))))))

;; ---------------------------------------------------------------------
;; ACT II — inference: status, optional model load, run, result.
;; ---------------------------------------------------------------------
(define (main)
  (let ((trained (train-from-huggingface)))
    (gnuai-open target)

    ;; 1. fleet status
    (format #t "[1] status : ~a~%" (gnuai 'status))

    ;; 2. conditional: load the trained model on /llm1 (node mode)
    (cond ((and model (file-exists? model))
           (format #t "[2] model given: ~a~%" model))
          (trained
           (format #t "[2] trained model: ~a~%" trained))
          (else
           (format #t "[2] no model — running untrained (verification mode)~%")))

    ;; 3. vectorize the prompt and submit the run
    (let* ((vec (map exact->inexact (text->vec prompt n-in)))
           (run-form `(run #:instances 1 #:topologies ,topology
                           #:input ,vec #:aggregate mean)))
      (format #t "[3] prompt : \"~a\"~%" prompt)
      (format #t "    vector : ~a~%" vec)
      (format #t "    run submitted: ~a~%" (gnuai run-form))

      ;; 4. read the answer
      (let ((res (gnuai 'result)))
        (cond ((string-contains res "\"state\": \"done\"")
               (format #t "[4] run result: ~a~%" res))
              (else
               (format #t "[4] run not done or invalid: ~a~%" res)))))
    (gnuai-close)))

(main)

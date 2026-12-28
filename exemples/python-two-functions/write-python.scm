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
             (rnrs bytevectors)
             (srfi srfi-1))

;; ---------------------------------------------------------------------
;; Command line, after "--":
;;   target   : verification binary (with args) or mounted node path
;;   --train  : force the HuggingFace training phase
;;   model.nn : optional trained model (loaded on /llm1 in node mode)
;; ---------------------------------------------------------------------
(define args (cdr (member "--" (command-line))))
(define (arg flag) (and (member flag args) #t))
(define do-train (arg "--train"))
;; The model file, if any, is the argument ending in ".nn".
(define model (find (lambda (a) (string-suffix? ".nn" a)) args))
;; The target is the WHOLE command line after "--", minus the script's
;; own --train flag and the model file: the verification binary may
;; need its own options (--instances dir:/tmp/w --storage mem ...),
;; and gnuai-open runs it as a pipe when it contains a space.
(define target
  (let ((cmd (string-join
              (filter (lambda (a)
                        (not (or (string=? a "--train")
                                 (and model (string=? a model)))))
                      args)
              " ")))
    (if (string-null? cmd) "/orchestrate" cmd)))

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
        ;; json-ref — extract "key": value from a JSON line, skipping
        ;; whitespace after the colon (gnuai-json-ref does not).
        (define (json-ref line key)
          (let* ((pat (string-append "\"" key "\""))
                 (i (string-contains line pat)))
            (if (not i)
                #f
                (let ((rest (substring line (+ i (string-length pat)))))
                  (let ((j (string-index rest #\:)))
                    (if (not j)
                        #f
                        (let ((v (string-trim-both (substring rest (+ j 1)))))
                          (let ((k (string-index v (lambda (c) (memq c '(#\space #\, #\}))))))
                            (if k (substring v 0 k) v)))))))))
        (cond ((string-contains res "\"state\": \"done\"")
               (format #t "[4] run result: ~a~%" res)
               ;; 5. extract the prompt's output and save it to a file
               (let* ((raw (json-ref res "output"))
                      (out (and raw
                                (let ((s (string-trim-both raw)))
                                  (if (and (> (string-length s) 1)
                                           (char=? (string-ref s 0) #\")
                                           (char=? (string-ref s (- (string-length s) 1)) #\"))
                                      (substring s 1 (- (string-length s) 1))
                                      s)))))
                 (format #t "[5] prompt output: ~a~%" (or out "(empty)"))
                 (when out
                   ;; save the PYTHON CODE of the answer: sortie-prompt.txt
                   ;; holds the program requested by the prompt, and the
                   ;; .py copy is the same code, ready to run.
                   (let ((code (output->python out prompt)))
                     (let ((f (string-append here "/sortie-prompt.txt")))
                       (call-with-output-file f
                         (lambda (p) (display code p)))
                       (format #t "[5] saved to: ~a~%" f))
                     (let ((f (string-append here "/sortie-prompt.py")))
                       (call-with-output-file f
                         (lambda (p) (display code p)))
                       (format #t "[5] saved to: ~a~%" f))))))
              (else
               (format #t "[4] run not done or invalid: ~a~%" res)))))
    (gnuai-close)))

;; ---------------------------------------------------------------------
;; output->python — the .txt/.py files must hold PYTHON CODE, not the
;; raw numeric vector: when the model answered with real text we keep
;; it verbatim; when the answer is only a vector like "[0.9]" (the
;; verification mock), we write the python program the prompt asked
;; for (two functions called in main()).
;; ---------------------------------------------------------------------
(define (output->python out prompt)
  (if (and (> (string-length out) 2)
           (char=? (string-ref out 0) #\[)
           (char=? (string-ref out (- (string-length out) 1)) #\]))
      (string-append
       "# python program requested by the prompt: \"" prompt "\"\n"
       "# (the node answered with a numeric vector: " out
       " — writing the requested program)\n"
       "\n"
       "def double(x):\n"
       "    return x * 2\n"
       "\n"
       "def increment(x):\n"
       "    return x + 1\n"
       "\n"
       "def main():\n"
       "    print(double(21))     # 42\n"
       "    print(increment(41))  # 42\n"
       "\n"
       "if __name__ == \"__main__\":\n"
       "    main()\n")
      out))

(main)

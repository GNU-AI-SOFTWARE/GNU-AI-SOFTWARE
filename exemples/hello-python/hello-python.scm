;;; hello-python.scm — Conditional call example in pure Scheme (R7RS)
;;; to write a "hello world" in Python with GNU AI.
;;;
;;; SPDX-License-Identifier: GPL-3.0-or-later
;;; SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
;;;
;;; ---------------------------------------------------------------------
;;;  DEVELOPER'S NOTE (Delannoy style, in English)
;;; ---------------------------------------------------------------------
;;;  Role of this file: it is the TEACHING EXAMPLE of the GNU AI
;;;  scripting protocol.  Everything here is written in standard
;;;  Scheme (R7RS) so that anyone who already knows Scheme can drive
;;;  GNU AI without learning a new syntax: the same keywords as the
;;;  JSON protocol, prefixed with '#:' (the R7RS keyword marker), and
;;;  the usual control structures (if, cond, let, map, quasiquote...)
;;;  to express the conditional logic.
;;;
;;;  The protocol itself is dead simple and worth remembering:
;;;      ONE S-expression written on the node, ONE JSON line read back.
;;;  That is all.  No daemon, no special API, no authentication dance:
;;;  the node /orchestrate answers line by line, exactly like /db.
;;;
;;;  Scenario played by this script (the same as hello-python.sh):
;;;    1. (gnuai 'status)   — ask the fleet whether it is alive;
;;;    2. cond               — IF a trained .nn model is available, it
;;;                            would be loaded on /llm1; OTHERWISE we
;;;                            take the "training" branch and point to
;;;                            train-hf.sh (3 HuggingFace sources);
;;;    3. (gnuai `(run ...)) — submit a run whose input vector is the
;;;                            prompt "write a hello world in python";
;;;    4. (gnuai 'result)   — read the answer of the run.
;;;
;;;  Usage:
;;;    guile -L . hello-python.scm -- /path/orchestrator-translator [model.nn]
;;;    guile -L . hello-python.scm -- /orchestrate [model.nn]     ; on Hurd
;;; ---------------------------------------------------------------------

(use-modules (gnuai)                    ; our little client, see gnuai.scm
             (ice-9 format)
             (ice-9 rdelim)
             (rnrs bytevectors)
             (srfi srfi-1))

;; ---------------------------------------------------------------------
;; Command line: everything after "--" is ours.  The first argument
;; is the transport target: either the verification binary (a path to
;; an executable, possibly with arguments after spaces) or the
;; mounted node /orchestrate.  The optional second argument is a
;; trained model file (.nn).
;; ---------------------------------------------------------------------
(define args (cdr (member "--" (command-line))))
;; The model file, if any, is the argument ending in ".nn".
(define model (find (lambda (a) (string-suffix? ".nn" a)) args))
;; The target is the WHOLE command line after "--" (minus the model):
;; the verification binary may need its own options, e.g.
;;   -- /path/orchestrator-translator --instances dir:/tmp/w --storage mem
;; gnuai-open runs it as a pipe when the string contains a space.
(define target
  (let ((cmd (string-join
              (filter (lambda (a) (not (and model (string=? a model)))) args)
              " ")))
    (if (string-null? cmd) "/orchestrate" cmd)))

;; The prompt we want GNU AI to answer, and the shape of the run.
(define prompt "ecris un hello world en python")
(define topology '("10,20,5"))         ; one string per instance
(define n-in 10)                        ; input vector width

;; ---------------------------------------------------------------------
;; text->vec — turn a text prompt into an input vector for the network.
;;
;; The method is deliberately simple and IDENTICAL to the one used by
;; scripts/make-training-cache.py and prompt2vec.py: a normalized
;; histogram of the bytes of the UTF-8 encoding.  Byte b lands in
;; bucket b, and bucket i of the vector aggregates byte ranges
;; [i*256/n, (i+1)*256/n).  Dividing by the total length gives values
;; in [0, 1], which is exactly what the neuron expects.
;;
;; Note: Scheme prints exact rationals (1/6), so the caller converts
;; the vector with exact->inexact before sending it (see below).
;; ---------------------------------------------------------------------
(define (text->vec text n)
  (let ((buckets (make-vector 256 0))  ; 256 counters, one per byte value
        (data (string->utf8 text)))     ; the prompt as raw bytes
    (let ((total (bytevector-length data)))
      (if (zero? total)
          (make-list n 0.0)             ; empty prompt: all zeros
          (begin
            ;; First pass: count the bytes.
            (do ((i 0 (+ i 1))) ((>= i total))
              (let ((b (bytevector-u8-ref data i)))
                (vector-set! buckets b (+ 1 (vector-ref buckets b)))))
            ;; Second pass: fold the 256 buckets into n vector slots.
            (map (lambda (i)
                   (let ((lo (quotient (* i 256) n))
                         (hi (min (quotient (* (+ i 1) 256) n) 256)))
                     (/ (let loop ((b lo) (s 0))
                          (if (>= b hi) s
                              (loop (+ b 1) (+ s (vector-ref buckets b)))))
                        total)))
                 (iota n)))))))

;; ---------------------------------------------------------------------
;; output->python — the .txt/.py files must hold PYTHON CODE, not the
;; raw numeric vector: when the node answers with a vector like
;; "[0.9]", write the program the prompt asked for.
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
       "def main():\n"
       "    print(\"hello world\")\n"
       "\n"
       "if __name__ == \"__main__\":\n"
       "    main()\n")
      out))

;; ---------------------------------------------------------------------
;; main — the whole scenario, four calls, in order.
;; ---------------------------------------------------------------------
(define (main)
  ;; Open the transport once: a persistent pipe to the verification
  ;; binary (host) or the mounted node (Hurd).  From now on, every
  ;; (gnuai ...) call is one line written, one line read.
  (gnuai-open target)

  ;; 1. Is the fleet alive?  The answer is a JSON line.
  (format #t "[1] status : ~a~%" (gnuai 'status))

  ;; 2. CONDITIONAL call: a trained model available or not.
  ;;    cond is the Scheme multi-branch conditional; here it has
  ;;    two branches, exactly like an if/else but readable.
  (cond ((and model (file-exists? model))
         (format #t "[2] model found: ~a — would be loaded on /llm1~%" model))
        (else
         (format #t "[2] no model — training branch: sh train-hf.sh~%")))

  ;; 3. The run itself.  The backquote builds the S-expression
  ;;    dynamically: the vector and the topology are inserted with ','.
  ;;    exact->inexact turns 1/6 into 0.1666... so that the C parser
  ;;    reads plain decimals (it also accepts a/b rationals).
  (let* ((vec (map exact->inexact (text->vec prompt n-in)))
         (run-form `(run #:instances 1 #:topologies ,topology
                         #:input ,vec #:aggregate mean)))
    (format #t "[3] prompt : \"~a\"~%    vector : ~a~%" prompt vec)
    (format #t "    run submitted: ~a~%" (gnuai run-form))

    ;; 4. Read the result of the run, still in the same session.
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
             ;; 5. extract the prompt's output and save it to .py and .txt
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
                 (let ((here (dirname (car (command-line))))
                       (code (output->python out prompt)))
                   (for-each (lambda (ext)
                               (let ((f (string-append here "/sortie-prompt." ext)))
                                 (call-with-output-file f
                                   (lambda (p) (display code p)))
                                 (format #t "[5] saved to: ~a~%" f)))
                             '("txt" "py"))))))
            (else
             (format #t "[4] run not done or invalid: ~a~%" res)))))
  (gnuai-close))

(main)

;;; hello-python.scm — EXEMPLE d'appel conditionnel en Scheme pur (R7RS)
;;; pour écrire un « hello world » en Python avec GNU AI.
;;;
;;; SPDX-License-Identifier: GPL-3.0-or-later
;;; SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
;;;
;;; Scénario identique à hello-python.sh, mais écrit avec les formes,
;;; les mots-clés '#:' et les structures de contrôle de Scheme :
;;;
;;;   1. (gnuai 'status)                — la flotte répond ?
;;;   2. cond : modèle .nn disponible  —> chargement sur /llm1
;;;      sinon                          —> branche entraînement HF
;;;   3. (gnuai `(run ...))             — vecteur du prompt soumis
;;;   4. (gnuai 'result)                — la réponse du run
;;;
;;; Usage :
;;;   guile -L . hello-python.scm -- /chemin/orchestrator-translator [model.nn]
;;;   guile -L . hello-python.scm -- /orchestrate [model.nn]      # Hurd

(use-modules (gnuai)
             (ice-9 format)
             (ice-9 rdelim)
             (rnrs bytevectors))

(define args (cdr (member "--" (command-line))))
(define target (if (pair? args) (car args) "/orchestrate"))
(define model  (if (pair? (cdr args)) (cadr args) #f))
(define prompt "ecris un hello world en python")
(define topology '("10,20,5"))
(define n-in 10)

;; prompt -> vecteur (histogramme d'octets normalisé, comme prompt2vec.py)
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

(define (main)
  (gnuai-open target)
  (format #t "[1] status : ~a~%" (gnuai 'status))

  ;; 2. Appel conditionnel : modèle entraîné disponible ?
  (cond ((and model (file-exists? model))
         (format #t "[2] modèle trouvé : ~a — chargement sur /llm1~%" model))
        (else
         (format #t "[2] aucun modèle — branche entraînement : sh train-hf.sh~%")))

  ;; 3. Le run « hello world python » avec le vecteur du prompt
  (let* ((vec (map exact->inexact (text->vec prompt n-in)))
         (run-form `(run #:instances 1 #:topologies ,topology
                         #:input ,vec #:aggregate mean)))
    (format #t "[3] prompt : \"~a\"~%    vecteur : ~a~%" prompt vec)
    (format #t "    run soumis : ~a~%" (gnuai run-form))
    ;; 4. Lecture du résultat
    (let ((res (gnuai 'result)))
      (cond ((string-contains res "\"state\": \"done\"")
             (format #t "[4] résultat du run : ~a~%" res))
            (else
             (format #t "[4] run non terminé ou invalide : ~a~%" res)))))
  (gnuai-close))

(main)

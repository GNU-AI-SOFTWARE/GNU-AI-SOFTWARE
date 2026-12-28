;;; prompt2vec.scm — port Lisp (Scheme R7RS) de prompt2vec.py :
;;; vectorise un prompt texte en vecteur d'entrée pour GNU AI
;;; (même histogramme d'octets normalisé que scripts/make-training-cache.py).
;;;
;;; SPDX-License-Identifier: GPL-3.0-or-later
;;; SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
;;;
;;; Usage:
;;;   guile prompt2vec.scm "ecris un hello world en python" 10
;;;   -> (0.083 0.167 ...)
;;; ---------------------------------------------------------------------

(use-modules (ice-9 format)
             (rnrs bytevectors))

;; text->vec — identical to prompt2vec.py / the text->vec of the
;; example scripts: normalized histogram of the UTF-8 bytes.
;; Byte b lands in bucket b; slot i of the vector aggregates byte
;; ranges [i*256/n, (i+1)*256/n), divided by the total length.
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
  (let* ((argv (cdr (command-line)))
         (text (if (pair? argv)
                   (car argv)
                   "ecris un hello world en python"))
         (n (if (pair? (cdr argv))
                (string->number (cadr argv))
                10)))
    ;; decimals like the JSON output of prompt2vec.py
    (format #t "~a~%" (map exact->inexact (text->vec text n)))))

(main)

;;; gnuai.scm — client Scheme (R7RS) pour scripter GNU AI.
;;;
;;; SPDX-License-Identifier: GPL-3.0-or-later
;;; SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
;;;
;;; Chaque appel est UNE S-expression écrite sur le nœud /orchestrate
;;; (ou /db), UNE ligne JSON lue en retour :
;;;
;;;   (gnuai-open "/orchestrate")          ; nœud monté (Hurd)
;;;   (gnuai-open "…/orchestrator-translator --instances dir:/tmp/w --storage mem")
;;;                                        ; binaire de vérification (host POSIX)
;;;   (gnuai 'status)                     => "{\"run_id\": 0, ...}"
;;;   (gnuai '(spec "r7rs"))              => "{\"command\": \"spec\", ...}"
;;;   (gnuai '(run #:instances 1 #:topologies ("2,4,1") #:input (0.5 0.3)
;;;                #:aggregate 'mean))
;;;   (gnuai 'result)
;;;
;;; Les mots-clés sont les keywords R7RS '#:' (mêmes noms que le JSON),
;;; les structures de contrôle usuelles (if cond when unless let let*
;;; map for-each lambda define) pilotent naturellement les appels.

(define-module (gnuai)
  #:use-module (ice-9 popen)
  #:use-module (ice-9 rdelim)
  #:use-module (ice-9 format)
  #:export (gnuai-open gnuai-close gnuai gnuai-json-ref))

(define *gnuai-port* #f)
(define *gnuai-node-mode* #f)

;; Ouvre le transport.  Si TARGET est un exécutable (ou une commande
;; contenant un espace), un processus persistant est lancé (mode
;; vérification stdio) ; sinon TARGET est un chemin de nœud monté
;; (/orchestrate, /db) ouvert en lecture+écriture.
(define (gnuai-open target)
  (close-port-if-open)
  (if (or (access? target X_OK)             ; exécutable -> processus stdio
          (string-any #\space target))     ; ou commande avec arguments
      (begin
        (set! *gnuai-port* (open-input-output-pipe target))
        (set! *gnuai-node-mode* #f))
      (begin
        (set! *gnuai-port* (open-file target "r+"))
        (set! *gnuai-node-mode* #t)))
  (setvbuf *gnuai-port* 'line)             ; une ligne écrite = une ligne lue
  *gnuai-port*)

(define (close-port-if-open)
  (when *gnuai-port*
    (catch #t
      (lambda () (close-port *gnuai-port*))
      (lambda args #f)))
  (set! *gnuai-port* #f))

(define (gnuai-close)
  (close-port-if-open))

;; Envoie UNE S-expression (la sérialise en ligne) et lit UNE ligne
;; de réponse JSON.  FORM est une forme Scheme quotée ou non.
(define (gnuai form)
  (unless *gnuai-port*
    (error "gnuai: transport non ouvert — (gnuai-open \"/orchestrate\") d'abord"))
  (let ((line (format #f "~s" (if (symbol? form) (list form) form))))
    (display line *gnuai-port*)
    (newline *gnuai-port*)
    (force-output *gnuai-port*)
    (let ((resp (read-line *gnuai-port*)))
      (if (eof-object? resp)
          "{\"invalid\": \"eof\"}"
          resp))))

;; Lecture assistée : extrait la valeur d'une clé "clé": dans la ligne
;; JSON (recherche textuelle simple, sans parser JSON complet).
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

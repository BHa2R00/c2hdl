;;;; DEPRECATED: retained for backup/reference. Use c2hdl.c for new development.
;;;; mealyopt.lisp -- basic-block superstate optimizer for asm2hdl.lisp output
;;;;
;;;; The input FSM spends one state on every assembly instruction.  This pass
;;;; schedules a straight-line block into one superstate when it has no memory
;;;; operation, or into one state per memory operation otherwise.  Register
;;;; dependencies inside a superstate are explicit blocking dataflow.  The
;;;; clocked case statement remains the only architectural state boundary.
;;;;
;;;; Usage: sbcl --script mealyopt.lisp -i input.v -o output.v

(require "asdf")
(require "cl-ppcre")

(defparameter *pc-name* "pc")
(defparameter *debug-comments* nil)

(defun mo-scan (regex string)
  (cl-ppcre:scan regex string))

(defun mo-replace (regex string replacement)
  (cl-ppcre:regex-replace-all regex string replacement))

(defun mo-trim (string)
  (string-trim '(#\Space #\Tab #\Return #\Newline) string))

(defun mo-read-lines (path)
  (with-open-file (stream path :direction :input)
    (loop for line = (read-line stream nil :eof)
          until (eq line :eof)
          collect (string-right-trim '(#\Return) line))))

(defun mo-join (strings)
  (with-output-to-string (out)
    (loop for string in strings
          for first = t then nil
          unless first do (write-char #\Newline out)
          do (write-string string out))))

(defun mo-hex (value)
  (format nil "'h~X" value))

(defstruct mo-instruction
  pc
  body
  next-pc
  memory-p
  control-p
  link-p)

(defun mo-strip-fallthrough (body)
  (mo-replace
   (concatenate 'string *pc-name* "\\s*<=\\s*" *pc-name*
                "\\s*\\+\\s*[0-9]+\\s*;\\s*")
   body ""))

(defun mo-memory-p (body)
  (and (or (mo-scan "if\\s*\\(\\s*!valid\\s*\\)" body)
           (mo-scan "\\bvalid\\s*<=" body))
       (mo-scan "\\baddr\\s*=" body)))

(defun mo-control-p (body)
  (let ((stripped (mo-strip-fallthrough body)))
    (and (mo-scan (concatenate 'string *pc-name* "\\s*<=") stripped) t)))

(defun mo-link-p (body)
  (and (mo-control-p body)
       (mo-scan (concatenate 'string "\\b[A-Za-z_][A-Za-z0-9_]*\\s*<=\\s*"
                             *pc-name* "\\s*\\+\\s*4\\s*;")
                body)
       (> (length (cl-ppcre:all-matches-as-strings
                   (concatenate 'string *pc-name* "\\s*<=") body))
          0)
       ;; JAL/JALR have both a pc assignment and a link-register assignment.
       (mo-scan (concatenate 'string *pc-name* "\\s*<=.*;.*\\b"
                             "[A-Za-z_][A-Za-z0-9_]*\\s*<=\\s*"
                             *pc-name* "\\s*\\+\\s*4")
                body)))

(defun mo-parse-instructions (lines)
  (let ((instructions '())
        (labels '())
        (case-seen nil))
    (dolist (line lines)
      (cl-ppcre:register-groups-bind (address)
          ("^//\\s*0x([0-9A-Fa-f]+)\\s+<[^>]+>:\\s*$" line)
        (push (parse-integer address :radix 16) labels))
      (cl-ppcre:register-groups-bind (address body)
          ("^'h([0-9A-Fa-f]+)\\s*:\\s*begin\\s*(.*)\\s*end\\s*$" line)
        (setf case-seen t)
        (let ((pc (parse-integer address :radix 16)))
          (push (make-mo-instruction
                 :pc pc :body (mo-trim body)
                 :memory-p (mo-memory-p body)
                 :control-p (mo-control-p body)
                 :link-p (mo-link-p body))
                instructions))))
    (unless case-seen
      (error "mealyopt: no asm2hdl case instructions found"))
    (setf instructions (nreverse instructions))
    (loop for rest on instructions
          for instruction = (car rest)
          do (setf (mo-instruction-next-pc instruction)
                   (if (cdr rest)
                       (mo-instruction-pc (cadr rest))
                       (+ 4 (mo-instruction-pc instruction)))))
    (values instructions labels)))

(defun mo-branch-targets (instructions)
  (let ((targets '()))
    (dolist (instruction instructions)
      (when (mo-instruction-control-p instruction)
        (push (mo-instruction-next-pc instruction) targets)
        (cl-ppcre:do-register-groups (target)
            ((concatenate 'string *pc-name* "\\s*<=\\s*([0-9]+)\\s*;")
             (mo-instruction-body instruction))
          (push (parse-integer target) targets))))
    targets))

(defun mo-make-leader-table (instructions labels)
  (let ((table (make-hash-table :test #'eql)))
    (dolist (pc (append labels (mo-branch-targets instructions)))
      (setf (gethash pc table) t))
    (when instructions
      (setf (gethash (mo-instruction-pc (car instructions)) table) t))
    table))

(defun mo-build-groups (instructions labels)
  "Return a list of instruction lists.  A group has at most one memory
operation, a control operation only at its end, and no internal entry point.
JAL/JALR stay as singleton states because their two nonblocking assignments
must observe the same old pc/register values."
  (let ((leaders (mo-make-leader-table instructions labels))
        (remaining instructions)
        (groups '()))
    (loop while remaining
          do (let ((group '())
                   (memory-seen nil))
               (loop while remaining
                     for instruction = (car remaining)
                     for first = (null group)
                     until (and (not first)
                                (or (gethash (mo-instruction-pc instruction) leaders)
                                    (mo-instruction-link-p instruction)
                                    (and memory-seen
                                         (mo-instruction-memory-p instruction))))
                     do (pop remaining)
                        (push instruction group)
                        (when (mo-instruction-memory-p instruction)
                          (setf memory-seen t))
                     when (mo-instruction-control-p instruction)
                       do (return))
               (unless group
                 (error "mealyopt: internal scheduler error at ~A"
                        (and remaining (mo-instruction-pc (car remaining)))))
               (push (nreverse group) groups)))
    (setf groups (nreverse groups))
    (assert (= (length instructions)
               (reduce #'+ groups :key #'length)))
    (dolist (group groups)
      (assert (<= (count-if #'mo-instruction-memory-p group) 1))
      (when (find-if #'mo-instruction-link-p group)
        (assert (= 1 (length group))))
      (let ((controls (remove-if-not #'mo-instruction-control-p group)))
        (assert (or (null controls)
                    (and (= 1 (length controls))
                         (eq (car controls) (car (last group))))))))
    groups))

(defun mo-emit-link-group (out group)
  "Keep JAL/JALR's simultaneous nonblocking assignments intact."
  (let ((instruction (car group)))
    (format out "'h~8,'0X : begin ~A <= ~A; ~A end~%"
            (mo-instruction-pc instruction) *pc-name*
            (mo-hex (mo-instruction-next-pc instruction))
            (mo-instruction-body instruction))))

(defun mo-split-memory-body (body)
  "Return the issue statements, load destination and load expression."
  (let ((load-start (mo-scan "if\\s*\\(\\s*ready\\s*\\)" body)))
    (if load-start
        (cl-ppcre:register-groups-bind (destination expression)
            ("^if\\s*\\(\\s*ready\\s*\\)\\s+([A-Za-z_][A-Za-z0-9_]*)\\s*<=\\s*(.*);\\s*$"
             (subseq body load-start))
          (values (mo-trim (subseq body 0 load-start)) destination expression))
        (values body nil nil))))

(defun mo-memory-issue (handshake)
  (cl-ppcre:register-groups-bind (issue)
      ("^if\\s*\\(\\s*!valid\\s*\\)\\s*begin\\s*(.*)\\s*end\\s*else\\s*if\\s*\\(\\s*valid\\s*&&\\s*!ready\\s*\\)\\s*begin\\s*.*\\s*end\\s*else\\s*if\\s*\\(\\s*valid\\s*&&\\s*ready\\s*\\)\\s*begin\\s*valid\\s*<=\\s*0\\s*;\\s*end\\s*$"
       handshake)
    (return-from mo-memory-issue issue))
  (error "mealyopt: unsupported memory handshake: ~A" handshake))

(defun mo-emit-direct-instruction (out instruction &key control)
  (format out "    // original 'h~X" (mo-instruction-pc instruction))
  (when *debug-comments*
    (format out " ~A" (mo-instruction-body instruction)))
  (terpri out)
  (format out "    ~A = ~A;~%" *pc-name*
          (mo-hex (mo-instruction-pc instruction)))
  (when control
    (format out "    ~A = ~A;~%" *pc-name*
            (mo-hex (mo-instruction-next-pc instruction))))
  (let ((body (mo-strip-fallthrough (mo-instruction-body instruction))))
    (setf body (mo-replace "<=" body "="))
    (when (> (length body) 0)
      (format out "    ~A~%" body)))
  (unless control
    (format out "    ~A = ~A;~%" *pc-name*
            (mo-hex (mo-instruction-next-pc instruction)))))

(defun mo-emit-direct-pure-group (out group)
  (format out "'h~8,'0X : begin~%" (mo-instruction-pc (car group)))
  (dolist (instruction group)
    (mo-emit-direct-instruction
     out instruction :control (mo-instruction-control-p instruction)))
  (format out "end~%"))

(defun mo-emit-direct-memory-group (out group)
  (let* ((memory (position-if #'mo-instruction-memory-p group))
         (leader (mo-hex (mo-instruction-pc (car group))))
         (prefix (subseq group 0 memory))
         (memory-instruction (nth memory group))
         (suffix (subseq group (1+ memory))))
    (multiple-value-bind (handshake load-destination load-expression)
        (mo-split-memory-body (mo-instruction-body memory-instruction))
      (let ((issue (mo-memory-issue handshake)))
        (setf issue
              (mo-replace
               (concatenate 'string *pc-name* "\\s*<=\\s*" *pc-name* "\\s*;")
               issue (concatenate 'string *pc-name* " <= " leader ";")))
        (format out "'h~8,'0X : begin~%" (mo-instruction-pc (car group)))
        (format out "    if(!valid) begin~%")
        (dolist (instruction prefix)
          (mo-emit-direct-instruction out instruction))
        (format out "      ~A~%" issue)
        (format out "    end~%")
        (format out "    else if(valid && !ready) begin ~A <= ~A; end~%"
                *pc-name* *pc-name*)
        (format out "    else if(valid && ready) begin~%")
        (format out "      valid <= 0;~%")
        (format out "      ~A = ~A;~%" *pc-name*
                (mo-hex (mo-instruction-next-pc memory-instruction)))
        (when load-destination
          (format out "      ~A = ~A;~%" load-destination load-expression))
        (dolist (instruction suffix)
          (mo-emit-direct-instruction
           out instruction :control (mo-instruction-control-p instruction)))
        (format out "    end~%")
        (format out "end~%")))))

(defun mo-emit-group (out group index)
  (declare (ignore index))
  (cond
    ((find-if #'mo-instruction-link-p group)
     (mo-emit-link-group out group))
    ((find-if #'mo-instruction-memory-p group)
     (mo-emit-direct-memory-group out group))
    (t
     (mo-emit-direct-pure-group out group))))

(defun mo-remove-default-pc (line)
  "asm2hdl's implicit pc+4 is invalid after superstate formation.  Every
emitted superstate therefore assigns its successor explicitly."
  (if (mo-scan (concatenate 'string "^\\s*" *pc-name* "\\s*<=\\s*\\(\\s*"
                            *pc-name* "\\s*>") line)
      "      // mealyopt: implicit pc increment moved into each superstate"
      line))

(defun mo-optimize-lines (lines)
  (let ((case-index (position-if (lambda (line) (mo-scan "^\\s*case\\s*\\(" line))
                                 lines))
        (endcase-index (position-if (lambda (line) (mo-scan "^\\s*endcase" line))
                                    lines)))
    (unless (and case-index endcase-index (< case-index endcase-index))
      (error "mealyopt: cannot locate case(pc) ... endcase"))
    (cl-ppcre:register-groups-bind (name)
        ("^\\s*case\\s*\\(\\s*([A-Za-z_][A-Za-z0-9_]*)\\s*\\)" (nth case-index lines))
      (setf *pc-name* name))
    (multiple-value-bind (instructions labels)
        (mo-parse-instructions (subseq lines case-index endcase-index))
      (let ((groups (mo-build-groups instructions labels))
            (optimized '()))
        (loop for line in (subseq lines 0 (1+ case-index))
              do (push (mo-remove-default-pc line) optimized))
        (setf optimized (nreverse optimized))
        ;; Preserve the original module/reset boilerplate and replace only the
        ;; instruction case arms with scheduled superstates.
        (values
         (concatenate 'string
                      (mo-join optimized) (string #\Newline)
                      (with-output-to-string (body)
                        (format body "// mealyopt: ~D instruction states -> ~D superstates~%"
                                (length instructions) (length groups))
                        (loop for group in groups
                              for index from 0
                              do (mo-emit-group body group index)))
                      (mo-join (subseq lines endcase-index)) (string #\Newline))
         (length instructions) (length groups)
         (reduce #'max groups :key #'length)
         (count-if (lambda (group) (find-if #'mo-instruction-memory-p group))
                   groups))))))

(defun mo-optimize-file (input output)
  (multiple-value-bind (text instruction-count group-count max-group memory-groups)
      (mo-optimize-lines (mo-read-lines input))
    (if output
        (with-open-file (out output :direction :output
                             :if-does-not-exist :create :if-exists :supersede)
          (write-string text out))
        (write-string text *standard-output*))
    (format *error-output*
            "mealyopt: ~D instruction states -> ~D superstates (~D% fewer), max ~D instructions/state, ~D memory superstates~%"
            instruction-count group-count
            (round (* 100 (- instruction-count group-count)) instruction-count)
            max-group memory-groups)))

(defun mo-usage ()
  (format t "Usage: sbcl --script mealyopt.lisp -i input.v -o output.v~%")
  (format t "  -i, -s FILE   asm2hdl-generated Verilog input~%")
  (format t "  -o FILE       optimized Verilog output (default: stdout)~%")
  (format t "  -g            retain original statements as comments~%")
  (format t "  -h            show this help~%"))

(let ((argv sb-ext:*posix-argv*)
      (input nil)
      (output nil))
  (loop for rest on (cdr argv)
        for argument = (car rest)
        do (cond
             ((and (member argument '("-i" "-s") :test #'string=)
                   (cdr rest))
              (setf input (cadr rest)))
             ((and (string= argument "-o") (cdr rest))
              (setf output (cadr rest)))
             ((string= argument "-g")
              (setf *debug-comments* t))
             ((member argument '("-h" "--help") :test #'string=)
              (mo-usage)
              (sb-ext:exit :code 0))))
  (if input
      (mo-optimize-file input output)
      (progn
        (mo-usage)
        (sb-ext:exit :code 2))))

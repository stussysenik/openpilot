(in-package :cl-user)

(defparameter *scenario* nil)

(defun bool-string (value)
  (if value "true" "false"))

(defun required-value (plist key)
  (let ((sentinel (gensym "MISSING")))
    (let ((value (getf plist key sentinel)))
      (if (eq value sentinel)
          (error "Missing required key ~a in scenario step ~a" key plist)
          value))))

(defun emit-row (step)
  (format t "~d,~,2f,~,2f,~,4f,~a,~a,~a,~a,~a~%"
          (required-value step :tick-ms)
          (coerce (required-value step :speed-mps) 'single-float)
          (coerce (required-value step :target-speed-mps) 'single-float)
          (coerce (required-value step :target-curvature) 'single-float)
          (bool-string (required-value step :can-ok))
          (bool-string (required-value step :camera-ok))
          (bool-string (required-value step :gps-ok))
          (bool-string (required-value step :driver-override))
          (required-value step :note)))

(defun main ()
  (let* ((args (cdr sb-ext:*posix-argv*))
         (scenario-path (or (first args)
                            (error "Usage: sbcl --script tools/lisp/export_scenario.lisp <scenario-file>"))))
    (load scenario-path)
    (unless (boundp '*scenario*)
      (error "Scenario file ~a did not define *scenario*" scenario-path))
    (format t "tick_ms,speed_mps,target_speed_mps,target_curvature,can_ok,camera_ok,gps_ok,driver_override,note~%")
    (dolist (step *scenario*)
      (emit-row step))))

(main)

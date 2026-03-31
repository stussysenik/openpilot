(in-package :cl-user)

(defparameter *scenario-name* "virtual-commute")

(defparameter *scenario*
  '((:tick-ms 0 :speed-mps 0.0 :target-speed-mps 4.0 :target-curvature 0.0 :can-ok t :camera-ok t :gps-ok t :driver-override nil :note "boot-rollout")
    (:tick-ms 500 :speed-mps 3.0 :target-speed-mps 8.0 :target-curvature 0.01 :can-ok t :camera-ok t :gps-ok t :driver-override nil :note "merge-lane")
    (:tick-ms 1000 :speed-mps 7.0 :target-speed-mps 11.0 :target-curvature 0.03 :can-ok t :camera-ok t :gps-ok t :driver-override nil :note "highway-bend")
    (:tick-ms 1500 :speed-mps 10.0 :target-speed-mps 10.0 :target-curvature 0.04 :can-ok t :camera-ok nil :gps-ok t :driver-override nil :note "camera-drop")
    (:tick-ms 2000 :speed-mps 9.0 :target-speed-mps 9.0 :target-curvature 0.02 :can-ok t :camera-ok t :gps-ok nil :driver-override nil :note "gps-jitter")
    (:tick-ms 2500 :speed-mps 8.0 :target-speed-mps 0.0 :target-curvature 0.0 :can-ok nil :camera-ok t :gps-ok t :driver-override nil :note "can-fault")
    (:tick-ms 3000 :speed-mps 6.0 :target-speed-mps 6.0 :target-curvature 0.01 :can-ok t :camera-ok t :gps-ok t :driver-override t :note "driver-override")
    (:tick-ms 3500 :speed-mps 5.0 :target-speed-mps 7.0 :target-curvature 0.02 :can-ok t :camera-ok t :gps-ok t :driver-override nil :note "recovery")))

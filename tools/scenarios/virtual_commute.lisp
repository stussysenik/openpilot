(in-package :cl-user)

(defparameter *scenario-name* "virtual-commute")

(defparameter *scenario*
  '((:tick-ms 0 :speed-mps 0.0 :target-speed-mps 4.0 :target-curvature 0.0 :can-rx-frames 128 :can-tx-frames 42 :camera-frames 12 :camera-latency-ms 24 :gps-satellites 10 :gps-horizontal-error-m 0.7 :driver-override nil :note "boot-rollout")
    (:tick-ms 500 :speed-mps 3.0 :target-speed-mps 8.0 :target-curvature 0.01 :can-rx-frames 122 :can-tx-frames 40 :camera-frames 12 :camera-latency-ms 28 :gps-satellites 10 :gps-horizontal-error-m 0.8 :driver-override nil :note "merge-lane")
    (:tick-ms 1000 :speed-mps 7.0 :target-speed-mps 11.0 :target-curvature 0.03 :can-rx-frames 118 :can-tx-frames 39 :camera-frames 12 :camera-latency-ms 31 :gps-satellites 9 :gps-horizontal-error-m 0.9 :driver-override nil :note "highway-bend")
    (:tick-ms 1500 :speed-mps 10.0 :target-speed-mps 12.0 :target-curvature 0.04 :can-rx-frames 112 :can-tx-frames 36 :camera-frames 2 :camera-latency-ms 180 :gps-satellites 9 :gps-horizontal-error-m 1.0 :driver-override nil :note "camera-drop")
    (:tick-ms 2000 :speed-mps 9.0 :target-speed-mps 10.5 :target-curvature 0.02 :can-rx-frames 108 :can-tx-frames 34 :camera-frames 11 :camera-latency-ms 35 :gps-satellites 4 :gps-horizontal-error-m 6.5 :driver-override nil :note "gps-jitter")
    (:tick-ms 2500 :speed-mps 8.0 :target-speed-mps 9.0 :target-curvature 0.0 :can-rx-frames 0 :can-tx-frames 0 :camera-frames 10 :camera-latency-ms 42 :gps-satellites 8 :gps-horizontal-error-m 1.2 :driver-override nil :note "can-fault")
    (:tick-ms 3000 :speed-mps 6.0 :target-speed-mps 6.0 :target-curvature 0.01 :can-rx-frames 126 :can-tx-frames 41 :camera-frames 12 :camera-latency-ms 27 :gps-satellites 9 :gps-horizontal-error-m 0.8 :driver-override t :note "driver-override")
    (:tick-ms 3500 :speed-mps 5.0 :target-speed-mps 7.0 :target-curvature 0.02 :can-rx-frames 130 :can-tx-frames 44 :camera-frames 13 :camera-latency-ms 23 :gps-satellites 11 :gps-horizontal-error-m 0.6 :driver-override nil :note "recovery")))

;; Hospital Pharmacy Automated Compounding Device Validation
;; A smart contract for verifying device accuracy, conducting gravimetric testing, and maintaining calibration records

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-device-inactive (err u105))
(define-constant err-test-failed (err u106))

;; Data Variables
(define-data-var device-counter uint u0)
(define-data-var test-counter uint u0)
(define-data-var calibration-counter uint u0)
(define-data-var technician-counter uint u0)

;; Data Maps
(define-map devices
    { device-id: uint }
    {
        name: (string-ascii 100),
        model: (string-ascii 50),
        serial-number: (string-ascii 50),
        calibration-interval: uint,
        last-calibration: uint,
        active: bool,
        compliant: bool
    }
)

(define-map validation-tests
    { test-id: uint }
    {
        device-id: uint,
        technician: principal,
        test-block: uint,
        test-type: (string-ascii 30),
        result-value: uint,
        tolerance-min: uint,
        tolerance-max: uint,
        passed: bool
    }
)

(define-map gravimetric-tests
    { test-id: uint }
    {
        device-id: uint,
        technician: principal,
        test-block: uint,
        expected-weight: uint,
        actual-weight: uint,
        precision-score: uint,
        passed: bool
    }
)

(define-map calibration-records
    { calibration-id: uint }
    {
        device-id: uint,
        technician: principal,
        calibration-block: uint,
        adjustment-made: bool,
        notes: (string-ascii 200),
        next-due: uint
    }
)

(define-map authorized-technicians
    { technician: principal }
    {
        name: (string-ascii 100),
        certification: (string-ascii 50),
        authorized-block: uint,
        active: bool
    }
)

(define-map device-compliance-history
    { device-id: uint, record-block: uint }
    {
        compliant: bool,
        reason: (string-ascii 100),
        checked-by: principal
    }
)

;; Read-only Functions
(define-read-only (get-device (device-id uint))
    (ok (map-get? devices { device-id: device-id }))
)

(define-read-only (get-validation-test (test-id uint))
    (ok (map-get? validation-tests { test-id: test-id }))
)

(define-read-only (get-gravimetric-test (test-id uint))
    (ok (map-get? gravimetric-tests { test-id: test-id }))
)

(define-read-only (get-calibration-record (calibration-id uint))
    (ok (map-get? calibration-records { calibration-id: calibration-id }))
)

(define-read-only (get-technician-info (technician principal))
    (ok (map-get? authorized-technicians { technician: technician }))
)

(define-read-only (get-compliance-status (device-id uint) (record-block uint))
    (ok (map-get? device-compliance-history { device-id: device-id, record-block: record-block }))
)

(define-read-only (get-device-counter)
    (ok (var-get device-counter))
)

(define-read-only (get-test-counter)
    (ok (var-get test-counter))
)

(define-read-only (get-calibration-counter)
    (ok (var-get calibration-counter))
)

(define-read-only (is-device-due-calibration (device-id uint))
    (let
        (
            (device-data (unwrap! (map-get? devices { device-id: device-id }) err-not-found))
            (last-cal (get last-calibration device-data))
            (interval (get calibration-interval device-data))
        )
        (ok (>= block-height (+ last-cal interval)))
    )
)

;; Public Functions

;; Register a new compounding device
(define-public (register-device (name (string-ascii 100)) (model (string-ascii 50)) (serial (string-ascii 50)) (cal-interval uint))
    (let
        (
            (new-device-id (+ (var-get device-counter) u1))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (> cal-interval u0) err-invalid-input)
        
        (map-set devices
            { device-id: new-device-id }
            {
                name: name,
                model: model,
                serial-number: serial,
                calibration-interval: cal-interval,
                last-calibration: block-height,
                active: true,
                compliant: true
            }
        )
        (var-set device-counter new-device-id)
        (ok new-device-id)
    )
)

;; Authorize a technician
(define-public (authorize-technician (technician principal) (name (string-ascii 100)) (cert (string-ascii 50)))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-none (map-get? authorized-technicians { technician: technician })) err-already-exists)
        
        (map-set authorized-technicians
            { technician: technician }
            {
                name: name,
                certification: cert,
                authorized-block: block-height,
                active: true
            }
        )
        (ok true)
    )
)

;; Record validation test
(define-public (record-validation-test (device-id uint) (test-type (string-ascii 30)) (result uint) (tol-min uint) (tol-max uint))
    (let
        (
            (new-test-id (+ (var-get test-counter) u1))
            (device-data (unwrap! (map-get? devices { device-id: device-id }) err-not-found))
            (tech-data (unwrap! (map-get? authorized-technicians { technician: tx-sender }) err-unauthorized))
            (test-passed (and (>= result tol-min) (<= result tol-max)))
        )
        (asserts! (get active device-data) err-device-inactive)
        (asserts! (get active tech-data) err-unauthorized)
        
        (map-set validation-tests
            { test-id: new-test-id }
            {
                device-id: device-id,
                technician: tx-sender,
                test-block: block-height,
                test-type: test-type,
                result-value: result,
                tolerance-min: tol-min,
                tolerance-max: tol-max,
                passed: test-passed
            }
        )
        (var-set test-counter new-test-id)
        (ok new-test-id)
    )
)

;; Record gravimetric test
(define-public (record-gravimetric-test (device-id uint) (expected uint) (actual uint))
    (let
        (
            (new-test-id (+ (var-get test-counter) u1))
            (device-data (unwrap! (map-get? devices { device-id: device-id }) err-not-found))
            (tech-data (unwrap! (map-get? authorized-technicians { technician: tx-sender }) err-unauthorized))
            (difference (if (> actual expected) (- actual expected) (- expected actual)))
            (precision (if (> expected u0) (/ (* difference u10000) expected) u0))
            (test-passed (<= precision u200))
        )
        (asserts! (get active device-data) err-device-inactive)
        (asserts! (get active tech-data) err-unauthorized)
        
        (map-set gravimetric-tests
            { test-id: new-test-id }
            {
                device-id: device-id,
                technician: tx-sender,
                test-block: block-height,
                expected-weight: expected,
                actual-weight: actual,
                precision-score: precision,
                passed: test-passed
            }
        )
        (var-set test-counter new-test-id)
        (ok new-test-id)
    )
)

;; Record calibration
(define-public (record-calibration (device-id uint) (adjustment bool) (notes (string-ascii 200)))
    (let
        (
            (new-cal-id (+ (var-get calibration-counter) u1))
            (device-data (unwrap! (map-get? devices { device-id: device-id }) err-not-found))
            (tech-data (unwrap! (map-get? authorized-technicians { technician: tx-sender }) err-unauthorized))
            (cal-interval (get calibration-interval device-data))
            (next-due-block (+ block-height cal-interval))
        )
        (asserts! (get active device-data) err-device-inactive)
        (asserts! (get active tech-data) err-unauthorized)
        
        (map-set calibration-records
            { calibration-id: new-cal-id }
            {
                device-id: device-id,
                technician: tx-sender,
                calibration-block: block-height,
                adjustment-made: adjustment,
                notes: notes,
                next-due: next-due-block
            }
        )
        
        (map-set devices
            { device-id: device-id }
            (merge device-data { last-calibration: block-height })
        )
        
        (var-set calibration-counter new-cal-id)
        (ok new-cal-id)
    )
)

;; Update device compliance status
(define-public (update-compliance-status (device-id uint) (compliant bool) (reason (string-ascii 100)))
    (let
        (
            (device-data (unwrap! (map-get? devices { device-id: device-id }) err-not-found))
            (tech-data (unwrap! (map-get? authorized-technicians { technician: tx-sender }) err-unauthorized))
        )
        (asserts! (get active tech-data) err-unauthorized)
        
        (map-set device-compliance-history
            { device-id: device-id, record-block: block-height }
            {
                compliant: compliant,
                reason: reason,
                checked-by: tx-sender
            }
        )
        
        (map-set devices
            { device-id: device-id }
            (merge device-data { compliant: compliant })
        )
        (ok true)
    )
)

;; Update device status
(define-public (update-device-status (device-id uint) (active bool))
    (let
        (
            (device-data (unwrap! (map-get? devices { device-id: device-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set devices
            { device-id: device-id }
            (merge device-data { active: active })
        )
        (ok true)
    )
)

;; Update technician status
(define-public (update-technician-status (technician principal) (active bool))
    (let
        (
            (tech-data (unwrap! (map-get? authorized-technicians { technician: technician }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set authorized-technicians
            { technician: technician }
            (merge tech-data { active: active })
        )
        (ok true)
    )
)

;; Update calibration interval
(define-public (update-calibration-interval (device-id uint) (new-interval uint))
    (let
        (
            (device-data (unwrap! (map-get? devices { device-id: device-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (> new-interval u0) err-invalid-input)
        
        (map-set devices
            { device-id: device-id }
            (merge device-data { calibration-interval: new-interval })
        )
        (ok true)
    )
)


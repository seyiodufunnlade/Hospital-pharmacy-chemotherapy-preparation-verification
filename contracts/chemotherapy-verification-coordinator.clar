;; Hospital Pharmacy Chemotherapy Preparation Verification Coordinator
;; Implement verification procedures, conduct double-checks, document preparation, prevent errors, and ensure oncology safety

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-already-verified (err u104))
(define-constant err-same-pharmacist (err u105))
(define-constant err-invalid-input (err u106))
(define-constant err-not-prepared (err u107))
(define-constant err-has-discrepancy (err u108))
(define-constant err-not-supervisor (err u109))
(define-constant err-already-released (err u110))

;; Order status constants
(define-constant status-pending u0)
(define-constant status-prepared u1)
(define-constant status-verified u2)
(define-constant status-discrepancy u3)
(define-constant status-resolved u4)
(define-constant status-released u5)
(define-constant status-cancelled u6)

;; Risk level constants
(define-constant risk-low u1)
(define-constant risk-medium u2)
(define-constant risk-high u3)
(define-constant risk-critical u4)

;; Data Variables
(define-data-var order-nonce uint u0)
(define-data-var total-orders uint u0)
(define-data-var verified-orders uint u0)
(define-data-var discrepancies-found uint u0)
(define-data-var errors-prevented uint u0)

;; Data Maps

;; Preparation orders
(define-map preparation-orders
  { order-id: uint }
  {
    patient-id: (string-ascii 64),
    physician: principal,
    drug-name: (string-ascii 256),
    drug-strength: (string-ascii 64),
    dosage: uint,
    dosage-unit: (string-ascii 32),
    route: (string-ascii 64),
    status: uint,
    risk-level: uint,
    ordered-at: uint,
    prepared-at: uint,
    verified-at: uint,
    released-at: uint,
    special-instructions: (string-ascii 512)
  }
)

;; Preparation records
(define-map preparation-records
  { order-id: uint }
  {
    primary-pharmacist: principal,
    drug-selection-verified: bool,
    dosage-calculated: uint,
    calculation-method: (string-ascii 256),
    mixing-procedure: (string-ascii 512),
    sterility-verified: bool,
    stability-verified: bool,
    expiration-time: uint,
    preparation-notes: (string-ascii 512)
  }
)

;; Verification records
(define-map verification-records
  { order-id: uint }
  {
    verifying-pharmacist: principal,
    drug-verified: bool,
    dosage-verified: bool,
    calculation-verified: bool,
    mixing-verified: bool,
    label-verified: bool,
    appearance-verified: bool,
    verification-passed: bool,
    verification-notes: (string-ascii 512)
  }
)

;; Discrepancy records
(define-map discrepancy-records
  { order-id: uint }
  {
    discrepancy-type: (string-ascii 128),
    description: (string-ascii 512),
    severity: uint,
    reported-by: principal,
    reported-at: uint,
    resolved: bool,
    resolution-notes: (string-ascii 512),
    resolved-by: (optional principal),
    resolved-at: uint
  }
)

;; Safety checks
(define-map safety-checks
  { order-id: uint }
  {
    allergy-checked: bool,
    interaction-checked: bool,
    dosage-range-verified: bool,
    route-verified: bool,
    bsa-verified: bool,
    renal-function-checked: bool,
    previous-admin-reviewed: bool,
    risk-assessment-complete: bool
  }
)

;; Pharmacist registry
(define-map pharmacists
  { pharmacist: principal }
  {
    name: (string-ascii 128),
    license-number: (string-ascii 64),
    oncology-certified: bool,
    active: bool,
    preparations-completed: uint,
    verifications-completed: uint
  }
)

;; Supervisor registry
(define-map supervisors
  { supervisor: principal }
  { active: bool }
)

;; Physician registry
(define-map physicians
  { physician: principal }
  {
    name: (string-ascii 128),
    specialty: (string-ascii 64),
    active: bool
  }
)

;; Initialize contract owner as supervisor
(map-set supervisors { supervisor: contract-owner } { active: true })

;; Private Functions

(define-private (is-supervisor (address principal))
  (default-to false (get active (map-get? supervisors { supervisor: address })))
)

(define-private (is-pharmacist (address principal))
  (default-to false (get active (map-get? pharmacists { pharmacist: address })))
)

(define-private (is-physician (address principal))
  (default-to false (get active (map-get? physicians { physician: address })))
)

(define-private (is-oncology-certified (pharmacist principal))
  (default-to false (get oncology-certified (map-get? pharmacists { pharmacist: pharmacist })))
)

;; Public Functions

;; Administrative Functions

(define-public (add-supervisor (supervisor principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set supervisors { supervisor: supervisor } { active: true }))
  )
)

(define-public (register-pharmacist
  (pharmacist principal)
  (name (string-ascii 128))
  (license-number (string-ascii 64))
  (oncology-certified bool)
)
  (begin
    (asserts! (is-supervisor tx-sender) err-unauthorized)
    (asserts! (> (len name) u0) err-invalid-input)
    (asserts! (> (len license-number) u0) err-invalid-input)
    (ok (map-set pharmacists
      { pharmacist: pharmacist }
      {
        name: name,
        license-number: license-number,
        oncology-certified: oncology-certified,
        active: true,
        preparations-completed: u0,
        verifications-completed: u0
      }
    ))
  )
)

(define-public (register-physician
  (physician principal)
  (name (string-ascii 128))
  (specialty (string-ascii 64))
)
  (begin
    (asserts! (is-supervisor tx-sender) err-unauthorized)
    (asserts! (> (len name) u0) err-invalid-input)
    (ok (map-set physicians
      { physician: physician }
      {
        name: name,
        specialty: specialty,
        active: true
      }
    ))
  )
)

;; Order Management

(define-public (create-order
  (patient-id (string-ascii 64))
  (drug-name (string-ascii 256))
  (drug-strength (string-ascii 64))
  (dosage uint)
  (dosage-unit (string-ascii 32))
  (route (string-ascii 64))
  (risk-level uint)
  (special-instructions (string-ascii 512))
)
  (let
    (
      (order-id (+ (var-get order-nonce) u1))
    )
    (asserts! (is-physician tx-sender) err-unauthorized)
    (asserts! (> (len patient-id) u0) err-invalid-input)
    (asserts! (> (len drug-name) u0) err-invalid-input)
    (asserts! (> dosage u0) err-invalid-input)
    (asserts! (and (>= risk-level risk-low) (<= risk-level risk-critical)) err-invalid-input)
    
    (map-set preparation-orders
      { order-id: order-id }
      {
        patient-id: patient-id,
        physician: tx-sender,
        drug-name: drug-name,
        drug-strength: drug-strength,
        dosage: dosage,
        dosage-unit: dosage-unit,
        route: route,
        status: status-pending,
        risk-level: risk-level,
        ordered-at: block-height,
        prepared-at: u0,
        verified-at: u0,
        released-at: u0,
        special-instructions: special-instructions
      }
    )
    
    (var-set order-nonce order-id)
    (var-set total-orders (+ (var-get total-orders) u1))
    (ok order-id)
  )
)

(define-public (cancel-order (order-id uint))
  (let
    (
      (order (unwrap! (map-get? preparation-orders { order-id: order-id }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender (get physician order)) (is-supervisor tx-sender)) err-unauthorized)
    (asserts! (is-eq (get status order) status-pending) err-invalid-status)
    
    (ok (map-set preparation-orders
      { order-id: order-id }
      (merge order { status: status-cancelled })
    ))
  )
)

;; Preparation Documentation

(define-public (conduct-safety-checks
  (order-id uint)
  (allergy-checked bool)
  (interaction-checked bool)
  (dosage-range-verified bool)
  (route-verified bool)
  (bsa-verified bool)
  (renal-function-checked bool)
  (previous-admin-reviewed bool)
)
  (let
    (
      (order (unwrap! (map-get? preparation-orders { order-id: order-id }) err-not-found))
    )
    (asserts! (is-pharmacist tx-sender) err-unauthorized)
    (asserts! (is-eq (get status order) status-pending) err-invalid-status)
    
    (ok (map-set safety-checks
      { order-id: order-id }
      {
        allergy-checked: allergy-checked,
        interaction-checked: interaction-checked,
        dosage-range-verified: dosage-range-verified,
        route-verified: route-verified,
        bsa-verified: bsa-verified,
        renal-function-checked: renal-function-checked,
        previous-admin-reviewed: previous-admin-reviewed,
        risk-assessment-complete: true
      }
    ))
  )
)

(define-public (document-preparation
  (order-id uint)
  (dosage-calculated uint)
  (calculation-method (string-ascii 256))
  (mixing-procedure (string-ascii 512))
  (expiration-time uint)
  (preparation-notes (string-ascii 512))
)
  (let
    (
      (order (unwrap! (map-get? preparation-orders { order-id: order-id }) err-not-found))
      (safety (unwrap! (map-get? safety-checks { order-id: order-id }) err-not-found))
      (pharmacist-info (unwrap! (map-get? pharmacists { pharmacist: tx-sender }) err-not-found))
    )
    (asserts! (is-pharmacist tx-sender) err-unauthorized)
    (asserts! (is-oncology-certified tx-sender) err-unauthorized)
    (asserts! (is-eq (get status order) status-pending) err-invalid-status)
    (asserts! (get risk-assessment-complete safety) err-invalid-status)
    (asserts! (> dosage-calculated u0) err-invalid-input)
    
    ;; Document preparation
    (map-set preparation-records
      { order-id: order-id }
      {
        primary-pharmacist: tx-sender,
        drug-selection-verified: true,
        dosage-calculated: dosage-calculated,
        calculation-method: calculation-method,
        mixing-procedure: mixing-procedure,
        sterility-verified: true,
        stability-verified: true,
        expiration-time: expiration-time,
        preparation-notes: preparation-notes
      }
    )
    
    ;; Update order status
    (map-set preparation-orders
      { order-id: order-id }
      (merge order { 
        status: status-prepared,
        prepared-at: block-height
      })
    )
    
    ;; Update pharmacist stats
    (map-set pharmacists
      { pharmacist: tx-sender }
      (merge pharmacist-info { 
        preparations-completed: (+ (get preparations-completed pharmacist-info) u1) 
      })
    )
    
    (ok true)
  )
)

;; Verification Process

(define-public (perform-verification
  (order-id uint)
  (drug-verified bool)
  (dosage-verified bool)
  (calculation-verified bool)
  (mixing-verified bool)
  (label-verified bool)
  (appearance-verified bool)
  (verification-notes (string-ascii 512))
)
  (let
    (
      (order (unwrap! (map-get? preparation-orders { order-id: order-id }) err-not-found))
      (preparation (unwrap! (map-get? preparation-records { order-id: order-id }) err-not-found))
      (pharmacist-info (unwrap! (map-get? pharmacists { pharmacist: tx-sender }) err-not-found))
      (verification-passed (and drug-verified (and dosage-verified (and calculation-verified (and mixing-verified (and label-verified appearance-verified))))))
    )
    (asserts! (is-pharmacist tx-sender) err-unauthorized)
    (asserts! (is-oncology-certified tx-sender) err-unauthorized)
    (asserts! (is-eq (get status order) status-prepared) err-not-prepared)
    (asserts! (not (is-eq tx-sender (get primary-pharmacist preparation))) err-same-pharmacist)
    
    ;; Document verification
    (map-set verification-records
      { order-id: order-id }
      {
        verifying-pharmacist: tx-sender,
        drug-verified: drug-verified,
        dosage-verified: dosage-verified,
        calculation-verified: calculation-verified,
        mixing-verified: mixing-verified,
        label-verified: label-verified,
        appearance-verified: appearance-verified,
        verification-passed: verification-passed,
        verification-notes: verification-notes
      }
    )
    
    ;; Update order status
    (map-set preparation-orders
      { order-id: order-id }
      (merge order { 
        status: (if verification-passed status-verified status-discrepancy),
        verified-at: block-height
      })
    )
    
    ;; Update pharmacist stats
    (map-set pharmacists
      { pharmacist: tx-sender }
      (merge pharmacist-info { 
        verifications-completed: (+ (get verifications-completed pharmacist-info) u1) 
      })
    )
    
    ;; Update global stats
    (if verification-passed
      (var-set verified-orders (+ (var-get verified-orders) u1))
      (var-set discrepancies-found (+ (var-get discrepancies-found) u1))
    )
    
    (ok verification-passed)
  )
)

;; Discrepancy Management

(define-public (report-discrepancy
  (order-id uint)
  (discrepancy-type (string-ascii 128))
  (description (string-ascii 512))
  (severity uint)
)
  (let
    (
      (order (unwrap! (map-get? preparation-orders { order-id: order-id }) err-not-found))
    )
    (asserts! (is-pharmacist tx-sender) err-unauthorized)
    (asserts! (or (is-eq (get status order) status-prepared) (is-eq (get status order) status-discrepancy)) err-invalid-status)
    (asserts! (> (len discrepancy-type) u0) err-invalid-input)
    (asserts! (and (>= severity risk-low) (<= severity risk-critical)) err-invalid-input)
    
    (map-set discrepancy-records
      { order-id: order-id }
      {
        discrepancy-type: discrepancy-type,
        description: description,
        severity: severity,
        reported-by: tx-sender,
        reported-at: block-height,
        resolved: false,
        resolution-notes: "",
        resolved-by: none,
        resolved-at: u0
      }
    )
    
    ;; Update order status
    (map-set preparation-orders
      { order-id: order-id }
      (merge order { status: status-discrepancy })
    )
    
    ;; Increment errors prevented counter
    (var-set errors-prevented (+ (var-get errors-prevented) u1))
    
    (ok true)
  )
)

(define-public (resolve-discrepancy
  (order-id uint)
  (resolution-notes (string-ascii 512))
)
  (let
    (
      (order (unwrap! (map-get? preparation-orders { order-id: order-id }) err-not-found))
      (discrepancy (unwrap! (map-get? discrepancy-records { order-id: order-id }) err-not-found))
    )
    (asserts! (is-supervisor tx-sender) err-not-supervisor)
    (asserts! (is-eq (get status order) status-discrepancy) err-invalid-status)
    (asserts! (not (get resolved discrepancy)) err-already-verified)
    
    ;; Update discrepancy record
    (map-set discrepancy-records
      { order-id: order-id }
      (merge discrepancy {
        resolved: true,
        resolution-notes: resolution-notes,
        resolved-by: (some tx-sender),
        resolved-at: block-height
      })
    )
    
    ;; Update order status
    (ok (map-set preparation-orders
      { order-id: order-id }
      (merge order { status: status-resolved })
    ))
  )
)

;; Release Authorization

(define-public (authorize-release (order-id uint))
  (let
    (
      (order (unwrap! (map-get? preparation-orders { order-id: order-id }) err-not-found))
      (verification (unwrap! (map-get? verification-records { order-id: order-id }) err-not-found))
    )
    (asserts! (or (is-supervisor tx-sender) (is-pharmacist tx-sender)) err-unauthorized)
    (asserts! (or (is-eq (get status order) status-verified) (is-eq (get status order) status-resolved)) err-invalid-status)
    (asserts! (get verification-passed verification) err-has-discrepancy)
    
    (ok (map-set preparation-orders
      { order-id: order-id }
      (merge order { 
        status: status-released,
        released-at: block-height
      })
    ))
  )
)

;; Read-only Functions

(define-read-only (get-order (order-id uint))
  (map-get? preparation-orders { order-id: order-id })
)

(define-read-only (get-preparation-record (order-id uint))
  (map-get? preparation-records { order-id: order-id })
)

(define-read-only (get-verification-record (order-id uint))
  (map-get? verification-records { order-id: order-id })
)

(define-read-only (get-discrepancy-record (order-id uint))
  (map-get? discrepancy-records { order-id: order-id })
)

(define-read-only (get-safety-checks (order-id uint))
  (map-get? safety-checks { order-id: order-id })
)

(define-read-only (get-pharmacist-info (pharmacist principal))
  (map-get? pharmacists { pharmacist: pharmacist })
)

(define-read-only (get-physician-info (physician principal))
  (map-get? physicians { physician: physician })
)

(define-read-only (get-total-orders)
  (var-get total-orders)
)

(define-read-only (get-verified-orders)
  (var-get verified-orders)
)

(define-read-only (get-discrepancies-found)
  (var-get discrepancies-found)
)

(define-read-only (get-errors-prevented)
  (var-get errors-prevented)
)

(define-read-only (get-verification-rate)
  (let
    (
      (total (var-get total-orders))
      (verified (var-get verified-orders))
    )
    (if (> total u0)
      (ok (/ (* verified u100) total))
      (ok u0)
    )
  )
)

(define-read-only (is-certified-pharmacist (pharmacist principal))
  (is-oncology-certified pharmacist)
)

(define-read-only (check-supervisor (address principal))
  (is-supervisor address)
)


;; title: chemotherapy-verification-coordinator
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;


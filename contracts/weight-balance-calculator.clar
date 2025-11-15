;; title: weight-balance-calculator
;; version: 1.0.0
;; summary: Aircraft weight and balance calculation system for flight safety
;; description: Calculate aircraft weight, determine center of gravity, verify loading limits,
;;              prevent unsafe configurations, and ensure flight safety compliance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-weight (err u103))
(define-constant err-invalid-arm (err u104))
(define-constant err-weight-exceeded (err u105))
(define-constant err-cg-out-of-limits (err u106))
(define-constant err-unauthorized (err u107))
(define-constant err-invalid-input (err u108))

;; Conversion factor: using integers with 2 decimal precision (multiply by 100)
(define-constant precision-factor u100)

;; Data Variables
(define-data-var aircraft-counter uint u0)
(define-data-var calculation-counter uint u0)

;; Data Maps

;; Aircraft registry: stores aircraft specifications and limits
(define-map aircraft-registry
  { aircraft-id: uint }
  {
    tail-number: (string-ascii 10),
    aircraft-type: (string-ascii 30),
    empty-weight: uint,
    empty-weight-arm: uint,
    max-takeoff-weight: uint,
    max-landing-weight: uint,
    forward-cg-limit: uint,
    aft-cg-limit: uint,
    owner: principal,
    is-active: bool
  }
)

;; Weight and balance calculations storage
(define-map calculations
  { calculation-id: uint }
  {
    aircraft-id: uint,
    total-weight: uint,
    total-moment: uint,
    cg-position: uint,
    is-safe: bool,
    calculated-by: principal,
    block-height: uint
  }
)

;; Loading items for detailed tracking
(define-map loading-items
  { calculation-id: uint, item-index: uint }
  {
    item-name: (string-ascii 50),
    item-weight: uint,
    item-arm: uint,
    item-moment: uint
  }
)

;; Authorized operators per aircraft
(define-map authorized-operators
  { aircraft-id: uint, operator: principal }
  { authorized: bool }
)

;; Public Functions

;; Register new aircraft with weight and CG limits
(define-public (register-aircraft
    (tail-number (string-ascii 10))
    (aircraft-type (string-ascii 30))
    (empty-weight uint)
    (empty-weight-arm uint)
    (max-takeoff-weight uint)
    (max-landing-weight uint)
    (forward-cg-limit uint)
    (aft-cg-limit uint))
  (let
    (
      (new-aircraft-id (+ (var-get aircraft-counter) u1))
    )
    (asserts! (> empty-weight u0) err-invalid-weight)
    (asserts! (> max-takeoff-weight empty-weight) err-invalid-weight)
    (asserts! (< forward-cg-limit aft-cg-limit) err-invalid-input)
    
    (map-set aircraft-registry
      { aircraft-id: new-aircraft-id }
      {
        tail-number: tail-number,
        aircraft-type: aircraft-type,
        empty-weight: empty-weight,
        empty-weight-arm: empty-weight-arm,
        max-takeoff-weight: max-takeoff-weight,
        max-landing-weight: max-landing-weight,
        forward-cg-limit: forward-cg-limit,
        aft-cg-limit: aft-cg-limit,
        owner: tx-sender,
        is-active: true
      }
    )
    
    (var-set aircraft-counter new-aircraft-id)
    (ok new-aircraft-id)
  )
)

;; Calculate weight and balance for an aircraft
(define-public (calculate-weight-balance
    (aircraft-id uint)
    (fuel-weight uint)
    (fuel-arm uint)
    (passenger-weight uint)
    (passenger-arm uint)
    (cargo-weight uint)
    (cargo-arm uint))
  (let
    (
      (aircraft-info (unwrap! (map-get? aircraft-registry { aircraft-id: aircraft-id }) err-not-found))
      (empty-weight (get empty-weight aircraft-info))
      (empty-arm (get empty-weight-arm aircraft-info))
      (empty-moment (* empty-weight empty-arm))
      (fuel-moment (* fuel-weight fuel-arm))
      (passenger-moment (* passenger-weight passenger-arm))
      (cargo-moment (* cargo-weight cargo-arm))
      (total-weight (+ (+ (+ empty-weight fuel-weight) passenger-weight) cargo-weight))
      (total-moment (+ (+ (+ empty-moment fuel-moment) passenger-moment) cargo-moment))
      (cg-position (/ total-moment total-weight))
      (max-weight (get max-takeoff-weight aircraft-info))
      (forward-limit (get forward-cg-limit aircraft-info))
      (aft-limit (get aft-cg-limit aircraft-info))
      (weight-ok (<= total-weight max-weight))
      (cg-ok (and (>= cg-position forward-limit) (<= cg-position aft-limit)))
      (is-safe (and weight-ok cg-ok))
      (new-calc-id (+ (var-get calculation-counter) u1))
    )
    
    (asserts! (get is-active aircraft-info) err-not-found)
    (asserts! (or (is-eq tx-sender (get owner aircraft-info))
                  (is-authorized-operator aircraft-id tx-sender)) err-unauthorized)
    
    ;; Store calculation results
    (map-set calculations
      { calculation-id: new-calc-id }
      {
        aircraft-id: aircraft-id,
        total-weight: total-weight,
        total-moment: total-moment,
        cg-position: cg-position,
        is-safe: is-safe,
        calculated-by: tx-sender,
        block-height: block-height
      }
    )
    
    (var-set calculation-counter new-calc-id)
    
    (ok {
      calculation-id: new-calc-id,
      total-weight: total-weight,
      cg-position: cg-position,
      is-safe: is-safe,
      weight-within-limits: weight-ok,
      cg-within-limits: cg-ok
    })
  )
)

;; Verify if a loading configuration is safe
(define-public (verify-loading-safety (aircraft-id uint) (total-weight uint) (cg-position uint))
  (let
    (
      (aircraft-info (unwrap! (map-get? aircraft-registry { aircraft-id: aircraft-id }) err-not-found))
      (max-weight (get max-takeoff-weight aircraft-info))
      (forward-limit (get forward-cg-limit aircraft-info))
      (aft-limit (get aft-cg-limit aircraft-info))
    )
    
    (asserts! (get is-active aircraft-info) err-not-found)
    (asserts! (<= total-weight max-weight) err-weight-exceeded)
    (asserts! (and (>= cg-position forward-limit) (<= cg-position aft-limit)) err-cg-out-of-limits)
    
    (ok true)
  )
)

;; Authorize operator for an aircraft
(define-public (authorize-operator (aircraft-id uint) (operator principal))
  (let
    (
      (aircraft-info (unwrap! (map-get? aircraft-registry { aircraft-id: aircraft-id }) err-not-found))
    )
    
    (asserts! (is-eq tx-sender (get owner aircraft-info)) err-owner-only)
    
    (map-set authorized-operators
      { aircraft-id: aircraft-id, operator: operator }
      { authorized: true }
    )
    
    (ok true)
  )
)

;; Revoke operator authorization
(define-public (revoke-operator (aircraft-id uint) (operator principal))
  (let
    (
      (aircraft-info (unwrap! (map-get? aircraft-registry { aircraft-id: aircraft-id }) err-not-found))
    )
    
    (asserts! (is-eq tx-sender (get owner aircraft-info)) err-owner-only)
    
    (map-set authorized-operators
      { aircraft-id: aircraft-id, operator: operator }
      { authorized: false }
    )
    
    (ok true)
  )
)

;; Update aircraft weight limits
(define-public (update-aircraft-limits
    (aircraft-id uint)
    (max-takeoff-weight uint)
    (forward-cg-limit uint)
    (aft-cg-limit uint))
  (let
    (
      (aircraft-info (unwrap! (map-get? aircraft-registry { aircraft-id: aircraft-id }) err-not-found))
    )
    
    (asserts! (is-eq tx-sender (get owner aircraft-info)) err-owner-only)
    (asserts! (> max-takeoff-weight (get empty-weight aircraft-info)) err-invalid-weight)
    (asserts! (< forward-cg-limit aft-cg-limit) err-invalid-input)
    
    (map-set aircraft-registry
      { aircraft-id: aircraft-id }
      (merge aircraft-info {
        max-takeoff-weight: max-takeoff-weight,
        forward-cg-limit: forward-cg-limit,
        aft-cg-limit: aft-cg-limit
      })
    )
    
    (ok true)
  )
)

;; Deactivate aircraft
(define-public (deactivate-aircraft (aircraft-id uint))
  (let
    (
      (aircraft-info (unwrap! (map-get? aircraft-registry { aircraft-id: aircraft-id }) err-not-found))
    )
    
    (asserts! (is-eq tx-sender (get owner aircraft-info)) err-owner-only)
    
    (map-set aircraft-registry
      { aircraft-id: aircraft-id }
      (merge aircraft-info { is-active: false })
    )
    
    (ok true)
  )
)

;; Read-only Functions

;; Get aircraft information
(define-read-only (get-aircraft-info (aircraft-id uint))
  (map-get? aircraft-registry { aircraft-id: aircraft-id })
)

;; Get calculation details
(define-read-only (get-calculation (calculation-id uint))
  (map-get? calculations { calculation-id: calculation-id })
)

;; Check if operator is authorized
(define-read-only (is-authorized-operator (aircraft-id uint) (operator principal))
  (default-to false
    (get authorized (map-get? authorized-operators { aircraft-id: aircraft-id, operator: operator }))
  )
)

;; Get current aircraft counter
(define-read-only (get-aircraft-count)
  (ok (var-get aircraft-counter))
)

;; Get current calculation counter
(define-read-only (get-calculation-count)
  (ok (var-get calculation-counter))
)

;; Calculate moment from weight and arm
(define-read-only (calculate-moment (weight uint) (arm uint))
  (ok (* weight arm))
)

;; Verify if weight is within limits
(define-read-only (check-weight-limit (aircraft-id uint) (proposed-weight uint))
  (match (map-get? aircraft-registry { aircraft-id: aircraft-id })
    aircraft-info (ok (<= proposed-weight (get max-takeoff-weight aircraft-info)))
    err-not-found
  )
)

;; Verify if CG is within limits
(define-read-only (check-cg-limit (aircraft-id uint) (cg-position uint))
  (match (map-get? aircraft-registry { aircraft-id: aircraft-id })
    aircraft-info (ok (and 
      (>= cg-position (get forward-cg-limit aircraft-info))
      (<= cg-position (get aft-cg-limit aircraft-info))
    ))
    err-not-found
  )
)


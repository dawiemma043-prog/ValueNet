;; ValueNet - Blockchain Real Estate Valuation Oracle
;; A decentralized pricing oracle for real estate properties with verified appraisals

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-insufficient-appraisals (err u105))
(define-constant err-property-not-registered (err u106))
(define-constant err-appraiser-not-authorized (err u107))
(define-constant err-duplicate-appraisal (err u108))
(define-constant err-invalid-amount (err u109))

;; Property type constants
(define-constant property-type-residential u1)
(define-constant property-type-commercial u2)
(define-constant property-type-industrial u3)
(define-constant property-type-land u4)
(define-constant property-type-mixed-use u5)

;; Minimum appraisals required for consensus
(define-constant min-appraisals-for-consensus u3)

;; Maximum reputation score
(define-constant max-reputation-score u1000)

;; Data Variables
(define-data-var total-properties uint u0)
(define-data-var total-appraisers uint u0)
(define-data-var total-valuations uint u0)
(define-data-var oracle-enabled bool true)

;; Data Maps

;; Property registry - stores property metadata
(define-map properties
  { property-id: uint }
  {
    owner: principal,
    location: (string-ascii 256),
    size: uint,
    property-type: uint,
    features: (string-ascii 256),
    registered-at: uint,
    last-valuation-at: uint,
    valuation-count: uint,
    current-valuation: uint,
    is-active: bool
  }
)

;; Appraiser registry - tracks authorized appraisers
(define-map appraisers
  { appraiser: principal }
  {
    authorized: bool,
    reputation-score: uint,
    total-valuations: uint,
    accurate-valuations: uint,
    joined-at: uint,
    certification-level: uint,
    is-active: bool
  }
)

;; Valuation records - individual appraisals
(define-map valuations
  { property-id: uint, appraiser: principal, valuation-id: uint }
  {
    amount: uint,
    submitted-at: uint,
    notes: (string-ascii 512),
    validated: bool,
    accuracy-score: uint
  }
)

;; Property valuation history - stores historical consensus valuations
(define-map valuation-history
  { property-id: uint, timestamp: uint }
  {
    consensus-valuation: uint,
    appraisal-count: uint,
    median-value: uint,
    mean-value: uint
  }
)

;; Appraiser submissions tracking - prevents duplicate appraisals
(define-map appraiser-property-submissions
  { appraiser: principal, property-id: uint }
  { last-submission-at: uint, submission-count: uint }
)

;; Property appraisal tracking
(define-map property-appraisal-tracking
  { property-id: uint }
  { appraisal-count: uint, last-appraisal-id: uint }
)

;; Administrative functions

(define-public (set-oracle-status (enabled bool))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (var-set oracle-enabled enabled))
  )
)

(define-public (authorize-appraiser (appraiser principal) (certification-level uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> certification-level u0) err-invalid-input)
    (asserts! (<= certification-level u5) err-invalid-input)
    
    (match (map-get? appraisers { appraiser: appraiser })
      existing-appraiser
        (ok (map-set appraisers
          { appraiser: appraiser }
          (merge existing-appraiser {
            authorized: true,
            certification-level: certification-level,
            is-active: true
          })
        ))
      (begin
        (map-set appraisers
          { appraiser: appraiser }
          {
            authorized: true,
            reputation-score: u500,
            total-valuations: u0,
            accurate-valuations: u0,
            joined-at: stacks-block-height,
            certification-level: certification-level,
            is-active: true
          }
        )
        (var-set total-appraisers (+ (var-get total-appraisers) u1))
        (ok true)
      )
    )
  )
)

(define-public (revoke-appraiser (appraiser principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (let ((appraiser-data (unwrap! (map-get? appraisers { appraiser: appraiser }) err-not-found)))
      (ok (map-set appraisers
        { appraiser: appraiser }
        (merge appraiser-data { authorized: false, is-active: false })
      ))
    )
  )
)

;; Property management functions

(define-public (register-property 
  (property-id uint)
  (location (string-ascii 256))
  (size uint)
  (property-type uint)
  (features (string-ascii 256))
)
  (begin
    (asserts! (var-get oracle-enabled) err-unauthorized)
    (asserts! (> property-id u0) err-invalid-input)
    (asserts! (> size u0) err-invalid-input)
    (asserts! (>= property-type property-type-residential) err-invalid-input)
    (asserts! (<= property-type property-type-mixed-use) err-invalid-input)
    (asserts! (is-none (map-get? properties { property-id: property-id })) err-already-exists)
    
    (map-set properties
      { property-id: property-id }
      {
        owner: tx-sender,
        location: location,
        size: size,
        property-type: property-type,
        features: features,
        registered-at: stacks-block-height,
        last-valuation-at: u0,
        valuation-count: u0,
        current-valuation: u0,
        is-active: true
      }
    )
    
    (var-set total-properties (+ (var-get total-properties) u1))
    (ok property-id)
  )
)

(define-public (update-property-metadata
  (property-id uint)
  (location (string-ascii 256))
  (features (string-ascii 256))
)
  (let ((property-data (unwrap! (map-get? properties { property-id: property-id }) err-property-not-registered)))
    (asserts! (is-eq tx-sender (get owner property-data)) err-unauthorized)
    (ok (map-set properties
      { property-id: property-id }
      (merge property-data {
        location: location,
        features: features
      })
    ))
  )
)

(define-public (deactivate-property (property-id uint))
  (let ((property-data (unwrap! (map-get? properties { property-id: property-id }) err-property-not-registered)))
    (asserts! (is-eq tx-sender (get owner property-data)) err-unauthorized)
    (ok (map-set properties
      { property-id: property-id }
      (merge property-data { is-active: false })
    ))
  )
)

;; Valuation submission and consensus

(define-public (submit-valuation
  (property-id uint)
  (amount uint)
  (notes (string-ascii 512))
)
  (let
    (
      (property-data (unwrap! (map-get? properties { property-id: property-id }) err-property-not-registered))
      (appraiser-data (unwrap! (map-get? appraisers { appraiser: tx-sender }) err-appraiser-not-authorized))
      (tracking (default-to 
        { appraisal-count: u0, last-appraisal-id: u0 }
        (map-get? property-appraisal-tracking { property-id: property-id })
      ))
      (new-valuation-id (+ (get last-appraisal-id tracking) u1))
    )
    
    (asserts! (var-get oracle-enabled) err-unauthorized)
    (asserts! (get authorized appraiser-data) err-appraiser-not-authorized)
    (asserts! (get is-active appraiser-data) err-appraiser-not-authorized)
    (asserts! (get is-active property-data) err-property-not-registered)
    (asserts! (> amount u0) err-invalid-amount)
    
    ;; Record the valuation
    (map-set valuations
      { property-id: property-id, appraiser: tx-sender, valuation-id: new-valuation-id }
      {
        amount: amount,
        submitted-at: stacks-block-height,
        notes: notes,
        validated: false,
        accuracy-score: u0
      }
    )
    
    ;; Update tracking
    (map-set property-appraisal-tracking
      { property-id: property-id }
      {
        appraisal-count: (+ (get appraisal-count tracking) u1),
        last-appraisal-id: new-valuation-id
      }
    )
    
    ;; Update appraiser submission record
    (map-set appraiser-property-submissions
      { appraiser: tx-sender, property-id: property-id }
      {
        last-submission-at: stacks-block-height,
        submission-count: (+ 
          (default-to u0 
            (get submission-count 
              (map-get? appraiser-property-submissions 
                { appraiser: tx-sender, property-id: property-id }
              )
            )
          )
          u1
        )
      }
    )
    
    ;; Update appraiser statistics
    (map-set appraisers
      { appraiser: tx-sender }
      (merge appraiser-data {
        total-valuations: (+ (get total-valuations appraiser-data) u1)
      })
    )
    
    ;; Update property with new valuation
    (map-set properties
      { property-id: property-id }
      (merge property-data {
        last-valuation-at: stacks-block-height,
        valuation-count: (+ (get valuation-count property-data) u1),
        current-valuation: amount
      })
    )
    
    (var-set total-valuations (+ (var-get total-valuations) u1))
    (ok new-valuation-id)
  )
)

(define-public (validate-valuation
  (property-id uint)
  (appraiser principal)
  (valuation-id uint)
  (accuracy-score uint)
)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= accuracy-score u100) err-invalid-input)
    
    (let
      (
        (valuation-data (unwrap! 
          (map-get? valuations { property-id: property-id, appraiser: appraiser, valuation-id: valuation-id })
          err-not-found
        ))
        (appraiser-data (unwrap! (map-get? appraisers { appraiser: appraiser }) err-not-found))
      )
      
      ;; Update valuation validation status
      (map-set valuations
        { property-id: property-id, appraiser: appraiser, valuation-id: valuation-id }
        (merge valuation-data {
          validated: true,
          accuracy-score: accuracy-score
        })
      )
      
      ;; Update appraiser reputation if high accuracy
      (if (>= accuracy-score u80)
        (let
          (
            (new-score (+ (get reputation-score appraiser-data) u10))
          )
          (map-set appraisers
            { appraiser: appraiser }
            (merge appraiser-data {
              accurate-valuations: (+ (get accurate-valuations appraiser-data) u1),
              reputation-score: (if (<= new-score max-reputation-score)
                new-score
                max-reputation-score
              )
            })
          )
        )
        (map-set appraisers
          { appraiser: appraiser }
          (merge appraiser-data {
            reputation-score: (if (>= (get reputation-score appraiser-data) u5)
              (- (get reputation-score appraiser-data) u5)
              u0
            )
          })
        )
      )
      
      (ok true)
    )
  )
)

;; Read-only functions for data retrieval

(define-read-only (get-property-info (property-id uint))
  (ok (map-get? properties { property-id: property-id }))
)

(define-read-only (get-property-valuation (property-id uint))
  (match (map-get? properties { property-id: property-id })
    property-data (ok (get current-valuation property-data))
    err-property-not-registered
  )
)

(define-read-only (get-appraiser-info (appraiser principal))
  (ok (map-get? appraisers { appraiser: appraiser }))
)

(define-read-only (get-valuation-details
  (property-id uint)
  (appraiser principal)
  (valuation-id uint)
)
  (ok (map-get? valuations { property-id: property-id, appraiser: appraiser, valuation-id: valuation-id }))
)

(define-read-only (get-appraiser-reputation (appraiser principal))
  (match (map-get? appraisers { appraiser: appraiser })
    appraiser-data (ok (get reputation-score appraiser-data))
    err-not-found
  )
)

(define-read-only (get-property-appraisal-count (property-id uint))
  (match (map-get? property-appraisal-tracking { property-id: property-id })
    tracking (ok (get appraisal-count tracking))
    (ok u0)
  )
)

(define-read-only (is-appraiser-authorized (appraiser principal))
  (match (map-get? appraisers { appraiser: appraiser })
    appraiser-data (ok (and (get authorized appraiser-data) (get is-active appraiser-data)))
    (ok false)
  )
)

(define-read-only (get-oracle-stats)
  (ok {
    total-properties: (var-get total-properties),
    total-appraisers: (var-get total-appraisers),
    total-valuations: (var-get total-valuations),
    oracle-enabled: (var-get oracle-enabled)
  })
)

(define-read-only (get-property-owner (property-id uint))
  (match (map-get? properties { property-id: property-id })
    property-data (ok (get owner property-data))
    err-property-not-registered
  )
)

(define-read-only (get-appraiser-submission-count (appraiser principal) (property-id uint))
  (match (map-get? appraiser-property-submissions { appraiser: appraiser, property-id: property-id })
    submission-data (ok (get submission-count submission-data))
    (ok u0)
  )
)

(define-read-only (calculate-appraiser-accuracy-rate (appraiser principal))
  (match (map-get? appraisers { appraiser: appraiser })
    appraiser-data
      (let
        (
          (total (get total-valuations appraiser-data))
          (accurate (get accurate-valuations appraiser-data))
        )
        (if (> total u0)
          (ok (/ (* accurate u100) total))
          (ok u0)
        )
      )
    err-not-found
  )
)

;; Helper function to check if property is active
(define-read-only (is-property-active (property-id uint))
  (match (map-get? properties { property-id: property-id })
    property-data (ok (get is-active property-data))
    (ok false)
  )
)

;; Get valuation history for a property
(define-read-only (get-valuation-history (property-id uint) (timestamp uint))
  (ok (map-get? valuation-history { property-id: property-id, timestamp: timestamp }))
)

;; Contract initialization
(begin
  (var-set oracle-enabled true)
  (var-set total-properties u0)
  (var-set total-appraisers u0)
  (var-set total-valuations u0)
)

;; title: valuenet-oracle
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


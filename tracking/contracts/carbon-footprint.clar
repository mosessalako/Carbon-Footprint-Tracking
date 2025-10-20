;; Carbon Footprint Tracking Smart Contract
;; Tracks carbon emissions, offsets, and credits for users and organizations

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-insufficient-credits (err u104))
(define-constant err-already-verified (err u105))
(define-constant err-not-verified (err u106))
(define-constant err-invalid-category (err u107))

;; Data Variables
(define-data-var total-emissions uint u0)
(define-data-var total-offsets uint u0)
(define-data-var total-credits-issued uint u0)
(define-data-var verifier-count uint u0)

;; Data Maps
(define-map user-profiles
    principal
    {
        total-emissions: uint,
        total-offsets: uint,
        carbon-credits: uint,
        registration-block: uint,
        verified: bool
    }
)

(define-map emission-records
    {user: principal, record-id: uint}
    {
        amount: uint,
        category: (string-ascii 50),
        timestamp: uint,
        verified: bool,
        verifier: (optional principal),
        description: (string-utf8 256)
    }
)

(define-map offset-records
    {user: principal, offset-id: uint}
    {
        amount: uint,
        method: (string-ascii 50),
        timestamp: uint,
        cost: uint,
        verified: bool
    }
)

(define-map user-record-count principal uint)
(define-map user-offset-count principal uint)
(define-map authorized-verifiers principal bool)
(define-map organization-profiles
    principal
    {
        name: (string-utf8 100),
        total-emissions: uint,
        verified: bool,
        registration-block: uint
    }
)

;; Read-only functions
(define-read-only (get-user-profile (user principal))
    (ok (default-to 
        {total-emissions: u0, total-offsets: u0, carbon-credits: u0, registration-block: u0, verified: false}
        (map-get? user-profiles user)
    ))
)

(define-read-only (get-emission-record (user principal) (record-id uint))
    (ok (map-get? emission-records {user: user, record-id: record-id}))
)

(define-read-only (get-offset-record (user principal) (offset-id uint))
    (ok (map-get? offset-records {user: user, offset-id: offset-id}))
)

(define-read-only (get-total-statistics)
    (ok {
        total-emissions: (var-get total-emissions),
        total-offsets: (var-get total-offsets),
        total-credits-issued: (var-get total-credits-issued),
        net-emissions: (if (> (var-get total-emissions) (var-get total-offsets))
            (- (var-get total-emissions) (var-get total-offsets))
            u0
        )
    })
)

(define-read-only (get-user-net-emissions (user principal))
    (let (
        (profile (unwrap! (map-get? user-profiles user) err-not-found))
    )
        (ok (if (> (get total-emissions profile) (get total-offsets profile))
            (- (get total-emissions profile) (get total-offsets profile))
            u0
        ))
    )
)

(define-read-only (is-verifier (user principal))
    (ok (default-to false (map-get? authorized-verifiers user)))
)

(define-read-only (get-user-record-count (user principal))
    (ok (default-to u0 (map-get? user-record-count user)))
)

;; Public functions
(define-public (register-user)
    (let (
        (existing-profile (map-get? user-profiles tx-sender))
    )
        (if (is-none existing-profile)
            (begin
                (map-set user-profiles tx-sender {
                    total-emissions: u0,
                    total-offsets: u0,
                    carbon-credits: u0,
                    registration-block: block-height,
                    verified: false
                })
                (ok true)
            )
            (ok false)
        )
    )
)

(define-public (record-emission (amount uint) (category (string-ascii 50)) (description (string-utf8 256)))
    (let (
        (profile (unwrap! (map-get? user-profiles tx-sender) err-not-found))
        (current-count (default-to u0 (map-get? user-record-count tx-sender)))
    )
        (asserts! (> amount u0) err-invalid-amount)
        (map-set emission-records
            {user: tx-sender, record-id: current-count}
            {
                amount: amount,
                category: category,
                timestamp: block-height,
                verified: false,
                verifier: none,
                description: description
            }
        )
        (map-set user-profiles tx-sender
            (merge profile {total-emissions: (+ (get total-emissions profile) amount)})
        )
        (map-set user-record-count tx-sender (+ current-count u1))
        (var-set total-emissions (+ (var-get total-emissions) amount))
        (ok current-count)
    )
)

(define-public (record-offset (amount uint) (method (string-ascii 50)) (cost uint))
    (let (
        (profile (unwrap! (map-get? user-profiles tx-sender) err-not-found))
        (current-count (default-to u0 (map-get? user-offset-count tx-sender)))
    )
        (asserts! (> amount u0) err-invalid-amount)
        (map-set offset-records
            {user: tx-sender, offset-id: current-count}
            {
                amount: amount,
                method: method,
                timestamp: block-height,
                cost: cost,
                verified: false
            }
        )
        (map-set user-profiles tx-sender
            (merge profile {total-offsets: (+ (get total-offsets profile) amount)})
        )
        (map-set user-offset-count tx-sender (+ current-count u1))
        (var-set total-offsets (+ (var-get total-offsets) amount))
        (ok current-count)
    )
)

(define-public (verify-emission (user principal) (record-id uint))
    (let (
        (record (unwrap! (map-get? emission-records {user: user, record-id: record-id}) err-not-found))
    )
        (asserts! (default-to false (map-get? authorized-verifiers tx-sender)) err-unauthorized)
        (asserts! (not (get verified record)) err-already-verified)
        (map-set emission-records
            {user: user, record-id: record-id}
            (merge record {verified: true, verifier: (some tx-sender)})
        )
        (ok true)
    )
)

(define-public (verify-offset (user principal) (offset-id uint))
    (let (
        (record (unwrap! (map-get? offset-records {user: user, offset-id: offset-id}) err-not-found))
    )
        (asserts! (default-to false (map-get? authorized-verifiers tx-sender)) err-unauthorized)
        (asserts! (not (get verified record)) err-already-verified)
        (map-set offset-records
            {user: user, offset-id: offset-id}
            (merge record {verified: true})
        )
        (ok true)
    )
)

(define-public (issue-carbon-credits (user principal) (amount uint))
    (let (
        (profile (unwrap! (map-get? user-profiles user) err-not-found))
    )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (> amount u0) err-invalid-amount)
        (map-set user-profiles user
            (merge profile {carbon-credits: (+ (get carbon-credits profile) amount)})
        )
        (var-set total-credits-issued (+ (var-get total-credits-issued) amount))
        (ok true)
    )
)

(define-public (transfer-credits (recipient principal) (amount uint))
    (let (
        (sender-profile (unwrap! (map-get? user-profiles tx-sender) err-not-found))
        (recipient-profile (unwrap! (map-get? user-profiles recipient) err-not-found))
    )
        (asserts! (>= (get carbon-credits sender-profile) amount) err-insufficient-credits)
        (asserts! (> amount u0) err-invalid-amount)
        (map-set user-profiles tx-sender
            (merge sender-profile {carbon-credits: (- (get carbon-credits sender-profile) amount)})
        )
        (map-set user-profiles recipient
            (merge recipient-profile {carbon-credits: (+ (get carbon-credits recipient-profile) amount)})
        )
        (ok true)
    )
)

(define-public (add-verifier (verifier principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (map-set authorized-verifiers verifier true)
        (var-set verifier-count (+ (var-get verifier-count) u1))
        (ok true)
    )
)

(define-public (remove-verifier (verifier principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (default-to false (map-get? authorized-verifiers verifier)) err-not-found)
        (map-set authorized-verifiers verifier false)
        (var-set verifier-count (- (var-get verifier-count) u1))
        (ok true)
    )
)

(define-public (register-organization (name (string-utf8 100)))
    (let (
        (existing-profile (map-get? user-profiles tx-sender))
    )
        (map-set organization-profiles tx-sender {
            name: name,
            total-emissions: u0,
            verified: false,
            registration-block: block-height
        })
        (if (is-none existing-profile)
            (map-set user-profiles tx-sender {
                total-emissions: u0,
                total-offsets: u0,
                carbon-credits: u0,
                registration-block: block-height,
                verified: false
            })
            true
        )
        (ok true)
    )
)

(define-public (verify-user-profile (user principal))
    (let (
        (profile (unwrap! (map-get? user-profiles user) err-not-found))
    )
        (asserts! (default-to false (map-get? authorized-verifiers tx-sender)) err-unauthorized)
        (map-set user-profiles user (merge profile {verified: true}))
        (ok true)
    )
)
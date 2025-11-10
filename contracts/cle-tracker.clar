;; CLE Tracker Smart Contract
;; Track CLE requirements, verify course completion, monitor credit hours, report to state bars, and ensure license compliance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-attorney-exists (err u102))
(define-constant err-attorney-not-found (err u103))
(define-constant err-course-not-found (err u104))
(define-constant err-completion-not-found (err u105))
(define-constant err-invalid-data (err u106))
(define-constant err-already-verified (err u107))

;; Data Variables
(define-data-var attorney-counter uint u0)
(define-data-var course-counter uint u0)
(define-data-var completion-counter uint u0)
(define-data-var report-counter uint u0)

;; Data Maps
(define-map attorneys
    uint
    {
        bar-number: (string-ascii 50),
        attorney-principal: principal,
        jurisdiction: (string-ascii 50),
        license-date: uint,
        specialties: (string-ascii 100),
        status: (string-ascii 20),
        total-credits: uint
    }
)

(define-map courses
    uint
    {
        course-name: (string-ascii 100),
        provider: (string-ascii 100),
        credit-hours: uint,
        category: (string-ascii 50),
        approved-by: (string-ascii 50),
        approval-date: uint,
        active: bool
    }
)

(define-map completions
    uint
    {
        attorney-id: uint,
        course-id: uint,
        completion-date: uint,
        certificate-hash: (string-ascii 64),
        verified: bool,
        verifier: (optional principal),
        verification-date: uint
    }
)

(define-map credit-hours
    { attorney-id: uint, category: (string-ascii 50) }
    { credits: uint }
)

(define-map compliance-reports
    uint
    {
        attorney-id: uint,
        reporting-period: uint,
        total-credits: uint,
        ethics-credits: uint,
        general-credits: uint,
        compliant: bool,
        report-date: uint,
        state-bar: (string-ascii 50)
    }
)

(define-map bar-number-to-id (string-ascii 50) uint)
(define-map authorized-providers principal bool)
(define-map authorized-verifiers principal bool)
(define-map state-bar-admins principal bool)

;; Authorization Functions
(define-public (add-provider (provider principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set authorized-providers provider true))
    )
)

(define-public (add-verifier (verifier principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set authorized-verifiers verifier true))
    )
)

(define-public (add-state-bar-admin (admin principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set state-bar-admins admin true))
    )
)

(define-public (remove-provider (provider principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-delete authorized-providers provider))
    )
)

(define-public (remove-verifier (verifier principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-delete authorized-verifiers verifier))
    )
)

;; Helper Functions
(define-private (is-provider (caller principal))
    (default-to false (map-get? authorized-providers caller))
)

(define-private (is-verifier (caller principal))
    (default-to false (map-get? authorized-verifiers caller))
)

(define-private (is-state-bar-admin (caller principal))
    (default-to false (map-get? state-bar-admins caller))
)

;; Attorney Management Functions
(define-public (register-attorney
    (bar-number (string-ascii 50))
    (jurisdiction (string-ascii 50))
    (license-date uint)
    (specialties (string-ascii 100)))
    (let
        (
            (new-id (+ (var-get attorney-counter) u1))
        )
        (asserts! (is-none (map-get? bar-number-to-id bar-number)) err-attorney-exists)
        (var-set attorney-counter new-id)
        (map-set bar-number-to-id bar-number new-id)
        (ok (map-set attorneys new-id {
            bar-number: bar-number,
            attorney-principal: tx-sender,
            jurisdiction: jurisdiction,
            license-date: license-date,
            specialties: specialties,
            status: "active",
            total-credits: u0
        }))
    )
)

(define-public (update-attorney-status (attorney-id uint) (new-status (string-ascii 20)))
    (let
        (
            (attorney-data (unwrap! (map-get? attorneys attorney-id) err-attorney-not-found))
        )
        (asserts! (or (is-eq tx-sender contract-owner)
                     (is-eq tx-sender (get attorney-principal attorney-data))
                     (is-state-bar-admin tx-sender)) err-not-authorized)
        (ok (map-set attorneys attorney-id
            (merge attorney-data { status: new-status })
        ))
    )
)

;; Course Management Functions
(define-public (add-course
    (course-name (string-ascii 100))
    (provider (string-ascii 100))
    (course-credit-hours uint)
    (category (string-ascii 50))
    (approved-by (string-ascii 50)))
    (let
        (
            (new-id (+ (var-get course-counter) u1))
        )
        (asserts! (or (is-eq tx-sender contract-owner) (is-provider tx-sender)) err-not-authorized)
        (asserts! (> course-credit-hours u0) err-invalid-data)
        (var-set course-counter new-id)
        (ok (map-set courses new-id {
            course-name: course-name,
            provider: provider,
            credit-hours: course-credit-hours,
            category: category,
            approved-by: approved-by,
            approval-date: block-height,
            active: true
        }))
    )
)

(define-public (deactivate-course (course-id uint))
    (let
        (
            (course-data (unwrap! (map-get? courses course-id) err-course-not-found))
        )
        (asserts! (or (is-eq tx-sender contract-owner) (is-provider tx-sender)) err-not-authorized)
        (ok (map-set courses course-id
            (merge course-data { active: false })
        ))
    )
)

;; Completion Tracking Functions
(define-public (record-completion
    (attorney-id uint)
    (course-id uint)
    (completion-date uint)
    (certificate-hash (string-ascii 64)))
    (let
        (
            (new-id (+ (var-get completion-counter) u1))
            (attorney-data (unwrap! (map-get? attorneys attorney-id) err-attorney-not-found))
            (course-data (unwrap! (map-get? courses course-id) err-course-not-found))
        )
        (asserts! (is-eq tx-sender (get attorney-principal attorney-data)) err-not-authorized)
        (var-set completion-counter new-id)
        (ok (map-set completions new-id {
            attorney-id: attorney-id,
            course-id: course-id,
            completion-date: completion-date,
            certificate-hash: certificate-hash,
            verified: false,
            verifier: none,
            verification-date: u0
        }))
    )
)

(define-public (verify-completion (completion-id uint))
    (let
        (
            (completion-data (unwrap! (map-get? completions completion-id) err-completion-not-found))
            (course-data (unwrap! (map-get? courses (get course-id completion-data)) err-course-not-found))
            (attorney-data (unwrap! (map-get? attorneys (get attorney-id completion-data)) err-attorney-not-found))
            (credit-key { attorney-id: (get attorney-id completion-data), category: (get category course-data) })
            (current-credits (default-to { credits: u0 } (map-get? credit-hours credit-key)))
        )
        (asserts! (or (is-eq tx-sender contract-owner) (is-verifier tx-sender)) err-not-authorized)
        (asserts! (not (get verified completion-data)) err-already-verified)
        
        ;; Update completion record
        (map-set completions completion-id
            (merge completion-data {
                verified: true,
                verifier: (some tx-sender),
                verification-date: block-height
            })
        )
        
        ;; Update credit hours for category
        (map-set credit-hours credit-key
            { credits: (+ (get credits current-credits) (get credit-hours course-data)) }
        )
        
        ;; Update attorney total credits
        (ok (map-set attorneys (get attorney-id completion-data)
            (merge attorney-data {
                total-credits: (+ (get total-credits attorney-data) (get credit-hours course-data))
            })
        ))
    )
)

;; Compliance Reporting Functions
(define-public (generate-compliance-report
    (attorney-id uint)
    (reporting-period uint)
    (state-bar (string-ascii 50)))
    (let
        (
            (new-id (+ (var-get report-counter) u1))
            (attorney-data (unwrap! (map-get? attorneys attorney-id) err-attorney-not-found))
            (ethics-key { attorney-id: attorney-id, category: "ethics" })
            (general-key { attorney-id: attorney-id, category: "general" })
            (ethics-credits (get credits (default-to { credits: u0 } (map-get? credit-hours ethics-key))))
            (general-credits (get credits (default-to { credits: u0 } (map-get? credit-hours general-key))))
            (total-credits (get total-credits attorney-data))
            (compliant (>= total-credits u12))
        )
        (asserts! (or (is-eq tx-sender (get attorney-principal attorney-data))
                     (is-state-bar-admin tx-sender)) err-not-authorized)
        (var-set report-counter new-id)
        (ok (map-set compliance-reports new-id {
            attorney-id: attorney-id,
            reporting-period: reporting-period,
            total-credits: total-credits,
            ethics-credits: ethics-credits,
            general-credits: general-credits,
            compliant: compliant,
            report-date: block-height,
            state-bar: state-bar
        }))
    )
)

;; Read-Only Functions
(define-read-only (get-attorney (attorney-id uint))
    (ok (map-get? attorneys attorney-id))
)

(define-read-only (get-attorney-by-bar-number (bar-number (string-ascii 50)))
    (match (map-get? bar-number-to-id bar-number)
        attorney-id (ok (map-get? attorneys attorney-id))
        (ok none)
    )
)

(define-read-only (get-course (course-id uint))
    (ok (map-get? courses course-id))
)

(define-read-only (get-completion (completion-id uint))
    (ok (map-get? completions completion-id))
)

(define-read-only (get-credit-hours (attorney-id uint) (category (string-ascii 50)))
    (ok (map-get? credit-hours { attorney-id: attorney-id, category: category }))
)

(define-read-only (get-compliance-report (report-id uint))
    (ok (map-get? compliance-reports report-id))
)

(define-read-only (get-attorney-count)
    (ok (var-get attorney-counter))
)

(define-read-only (get-course-count)
    (ok (var-get course-counter))
)

(define-read-only (get-completion-count)
    (ok (var-get completion-counter))
)

(define-read-only (get-report-count)
    (ok (var-get report-counter))
)

(define-read-only (is-authorized-provider (provider principal))
    (ok (is-provider provider))
)

(define-read-only (is-authorized-verifier (verifier principal))
    (ok (is-verifier verifier))
)

(define-read-only (is-authorized-state-bar-admin (admin principal))
    (ok (is-state-bar-admin admin))
)


;; title: cle-tracker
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


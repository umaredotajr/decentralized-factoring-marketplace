;; receivables-factor
;; Decentralized factoring marketplace for automated accounts receivable financing
;; with AI-driven risk assessment and instant funding capabilities

;; constants
(define-constant ERR_UNAUTHORIZED (err u1))
(define-constant ERR_INVALID_INVOICE (err u2))
(define-constant ERR_INSUFFICIENT_FUNDS (err u3))
(define-constant ERR_INVOICE_ALREADY_EXISTS (err u4))
(define-constant ERR_INVOICE_NOT_FOUND (err u5))
(define-constant ERR_INVALID_AMOUNT (err u6))
(define-constant ERR_PAYMENT_FAILED (err u7))
(define-constant ERR_ALREADY_FUNDED (err u8))
(define-constant ERR_NOT_DUE (err u9))
(define-constant ERR_ALREADY_PAID (err u10))
(define-constant CONTRACT_OWNER tx-sender)
(define-constant MIN_INVOICE_AMOUNT u100)
(define-constant MAX_INVOICE_AMOUNT u1000000)
(define-constant PLATFORM_FEE_RATE u3) ;; 3%
(define-constant MIN_RISK_SCORE u1)
(define-constant MAX_RISK_SCORE u100)

;; data maps and vars
(define-map invoices
    { invoice-id: uint }
    {
        seller: principal,
        buyer: principal,
        amount: uint,
        due-date: uint,
        risk-score: uint,
        status: (string-ascii 20),
        funded-amount: uint,
        funder: (optional principal),
        created-at: uint,
        paid-at: (optional uint)
    }
)

(define-map liquidity-providers
    { provider: principal }
    {
        total-provided: uint,
        available-balance: uint,
        risk-tolerance: uint,
        active-investments: uint,
        total-returns: uint
    }
)

(define-map payment-history
    { buyer: principal, invoice-id: uint }
    {
        payment-date: uint,
        amount-paid: uint,
        late-payment: bool,
        days-overdue: uint
    }
)

(define-map risk-assessments
    { buyer: principal }
    {
        credit-score: uint,
        payment-history-score: uint,
        total-invoices: uint,
        successful-payments: uint,
        average-days-to-pay: uint,
        last-updated: uint
    }
)

(define-data-var next-invoice-id uint u1)
(define-data-var total-invoices-processed uint u0)
(define-data-var total-volume-processed uint u0)
(define-data-var platform-revenue uint u0)

;; private functions
(define-private (min (a uint) (b uint))
    (if (< a b) a b)
)

(define-private (max (a uint) (b uint))
    (if (> a b) a b)
)

(define-private (calculate-risk-score (buyer principal))
    (let (
        (assessment (default-to
            { credit-score: u50, payment-history-score: u50, total-invoices: u0, successful-payments: u0, average-days-to-pay: u30, last-updated: u0 }
            (map-get? risk-assessments { buyer: buyer })
        ))
        (base-score (get credit-score assessment))
        (history-score (get payment-history-score assessment))
        (success-rate (if (> (get total-invoices assessment) u0)
            (/ (* (get successful-payments assessment) u100) (get total-invoices assessment))
            u50
        ))
    )
    (min u100 (max u1 (/ (+ base-score history-score success-rate) u3)))
    )
)

(define-private (calculate-funding-amount (invoice-amount uint) (risk-score uint))
    (let (
        (risk-discount (if (> risk-score u80) u5
                      (if (> risk-score u60) u10
                      (if (> risk-score u40) u15 u20))))
        (discounted-amount (- invoice-amount (/ (* invoice-amount risk-discount) u100)))
        (platform-fee (/ (* discounted-amount PLATFORM_FEE_RATE) u100))
    )
    (- discounted-amount platform-fee)
    )
)

(define-private (update-risk-assessment (buyer principal) (payment-success bool) (days-to-pay uint))
    (let (
        (current-assessment (default-to
            { credit-score: u50, payment-history-score: u50, total-invoices: u0, successful-payments: u0, average-days-to-pay: u30, last-updated: u0 }
            (map-get? risk-assessments { buyer: buyer })
        ))
        (new-total (+ (get total-invoices current-assessment) u1))
        (new-successful (if payment-success (+ (get successful-payments current-assessment) u1) (get successful-payments current-assessment)))
        (new-average-days (/ (+ (* (get average-days-to-pay current-assessment) (get total-invoices current-assessment)) days-to-pay) new-total))
        (new-history-score (if payment-success
            (min u100 (+ (get payment-history-score current-assessment) u2))
            (max u1 (- (get payment-history-score current-assessment) u5))
        ))
    )
    (map-set risk-assessments { buyer: buyer }
        {
            credit-score: (get credit-score current-assessment),
            payment-history-score: new-history-score,
            total-invoices: new-total,
            successful-payments: new-successful,
            average-days-to-pay: new-average-days,
            last-updated: block-height
        }
    )
    )
)

(define-private (match-liquidity-provider (required-amount uint) (risk-score uint))
    (let (
        ;; Simple matching logic - in production, this would be more sophisticated
        (provider-data (default-to
            { total-provided: u0, available-balance: u0, risk-tolerance: u50, active-investments: u0, total-returns: u0 }
            (map-get? liquidity-providers { provider: CONTRACT_OWNER })
        ))
    )
    (if (and (>= (get available-balance provider-data) required-amount)
             (>= (get risk-tolerance provider-data) risk-score))
        (some CONTRACT_OWNER)
        none
    )
    )
)

;; public functions
(define-public (register-liquidity-provider (initial-deposit uint) (risk-tolerance uint))
    (let (
        (current-provider (map-get? liquidity-providers { provider: tx-sender }))
    )
    (asserts! (>= initial-deposit u1000) ERR_INVALID_AMOUNT)
    (asserts! (and (>= risk-tolerance MIN_RISK_SCORE) (<= risk-tolerance MAX_RISK_SCORE)) ERR_INVALID_AMOUNT)
    
    (if (is-some current-provider)
        (let ((provider-data (unwrap-panic current-provider)))
            (map-set liquidity-providers { provider: tx-sender }
                {
                    total-provided: (+ (get total-provided provider-data) initial-deposit),
                    available-balance: (+ (get available-balance provider-data) initial-deposit),
                    risk-tolerance: risk-tolerance,
                    active-investments: (get active-investments provider-data),
                    total-returns: (get total-returns provider-data)
                }
            )
        )
        (map-set liquidity-providers { provider: tx-sender }
            {
                total-provided: initial-deposit,
                available-balance: initial-deposit,
                risk-tolerance: risk-tolerance,
                active-investments: u0,
                total-returns: u0
            }
        )
    )
    (ok true)
    )
)

(define-public (submit-invoice (buyer principal) (amount uint) (due-date uint))
    (let (
        (invoice-id (var-get next-invoice-id))
        (risk-score (calculate-risk-score buyer))
    )
    (asserts! (and (>= amount MIN_INVOICE_AMOUNT) (<= amount MAX_INVOICE_AMOUNT)) ERR_INVALID_AMOUNT)
    (asserts! (> due-date block-height) ERR_INVALID_INVOICE)
    (asserts! (is-none (map-get? invoices { invoice-id: invoice-id })) ERR_INVOICE_ALREADY_EXISTS)
    
    (map-set invoices { invoice-id: invoice-id }
        {
            seller: tx-sender,
            buyer: buyer,
            amount: amount,
            due-date: due-date,
            risk-score: risk-score,
            status: "pending",
            funded-amount: u0,
            funder: none,
            created-at: block-height,
            paid-at: none
        }
    )
    
    (var-set next-invoice-id (+ invoice-id u1))
    (var-set total-invoices-processed (+ (var-get total-invoices-processed) u1))
    
    (ok invoice-id)
    )
)

(define-public (fund-invoice (invoice-id uint))
    (let (
        (invoice-data (unwrap! (map-get? invoices { invoice-id: invoice-id }) ERR_INVOICE_NOT_FOUND))
        (funding-amount (calculate-funding-amount (get amount invoice-data) (get risk-score invoice-data)))
        (provider (match-liquidity-provider funding-amount (get risk-score invoice-data)))
    )
    (asserts! (is-eq (get status invoice-data) "pending") ERR_ALREADY_FUNDED)
    (asserts! (is-some provider) ERR_INSUFFICIENT_FUNDS)
    
    (let (
        (funder (unwrap-panic provider))
        (provider-data (unwrap-panic (map-get? liquidity-providers { provider: funder })))
    )
    ;; Update liquidity provider data
    (map-set liquidity-providers { provider: funder }
        {
            total-provided: (get total-provided provider-data),
            available-balance: (- (get available-balance provider-data) funding-amount),
            risk-tolerance: (get risk-tolerance provider-data),
            active-investments: (+ (get active-investments provider-data) u1),
            total-returns: (get total-returns provider-data)
        }
    )
    
    ;; Update invoice data
    (map-set invoices { invoice-id: invoice-id }
        {
            seller: (get seller invoice-data),
            buyer: (get buyer invoice-data),
            amount: (get amount invoice-data),
            due-date: (get due-date invoice-data),
            risk-score: (get risk-score invoice-data),
            status: "funded",
            funded-amount: funding-amount,
            funder: (some funder),
            created-at: (get created-at invoice-data),
            paid-at: none
        }
    )
    
    (var-set total-volume-processed (+ (var-get total-volume-processed) funding-amount))
    (ok funding-amount)
    )
    )
)

(define-public (collect-payment (invoice-id uint))
    (let (
        (invoice-data (unwrap! (map-get? invoices { invoice-id: invoice-id }) ERR_INVOICE_NOT_FOUND))
    )
    (asserts! (is-eq (get status invoice-data) "funded") ERR_INVALID_INVOICE)
    (asserts! (>= block-height (get due-date invoice-data)) ERR_NOT_DUE)
    (asserts! (is-eq tx-sender (get buyer invoice-data)) ERR_UNAUTHORIZED)
    
    (let (
        (payment-amount (get amount invoice-data))
        (funder (unwrap-panic (get funder invoice-data)))
        (provider-data (unwrap-panic (map-get? liquidity-providers { provider: funder })))
        (days-overdue (if (> block-height (get due-date invoice-data))
                        (- block-height (get due-date invoice-data))
                        u0))
    )
    ;; Record payment history
    (map-set payment-history { buyer: (get buyer invoice-data), invoice-id: invoice-id }
        {
            payment-date: block-height,
            amount-paid: payment-amount,
            late-payment: (> days-overdue u0),
            days-overdue: days-overdue
        }
    )
    
    ;; Update risk assessment
    (update-risk-assessment (get buyer invoice-data) true (- block-height (get created-at invoice-data)))
    
    ;; Update liquidity provider
    (map-set liquidity-providers { provider: funder }
        {
            total-provided: (get total-provided provider-data),
            available-balance: (+ (get available-balance provider-data) payment-amount),
            risk-tolerance: (get risk-tolerance provider-data),
            active-investments: (- (get active-investments provider-data) u1),
            total-returns: (+ (get total-returns provider-data) (- payment-amount (get funded-amount invoice-data)))
        }
    )
    
    ;; Update invoice status
    (map-set invoices { invoice-id: invoice-id }
        {
            seller: (get seller invoice-data),
            buyer: (get buyer invoice-data),
            amount: (get amount invoice-data),
            due-date: (get due-date invoice-data),
            risk-score: (get risk-score invoice-data),
            status: "paid",
            funded-amount: (get funded-amount invoice-data),
            funder: (get funder invoice-data),
            created-at: (get created-at invoice-data),
            paid-at: (some block-height)
        }
    )
    
    ;; Update platform revenue
    (let ((platform-fee (/ (* payment-amount PLATFORM_FEE_RATE) u100)))
        (var-set platform-revenue (+ (var-get platform-revenue) platform-fee))
    )
    
    (ok payment-amount)
    )
    )
)

;; read-only functions
(define-read-only (get-invoice-details (invoice-id uint))
    (map-get? invoices { invoice-id: invoice-id })
)

(define-read-only (get-risk-score (buyer principal))
    (calculate-risk-score buyer)
)

(define-read-only (get-provider-info (provider principal))
    (map-get? liquidity-providers { provider: provider })
)

(define-read-only (get-payment-history (buyer principal) (invoice-id uint))
    (map-get? payment-history { buyer: buyer, invoice-id: invoice-id })
)

(define-read-only (get-platform-stats)
    {
        total-invoices: (var-get total-invoices-processed),
        total-volume: (var-get total-volume-processed),
        platform-revenue: (var-get platform-revenue),
        next-invoice-id: (var-get next-invoice-id)
    }
)

;; Print Credits Smart Contract
;; Digital credit system for peer-to-peer 3D printing marketplace
;; Features: credit purchase, transfers, escrow, automatic payments

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_INSUFFICIENT_CREDITS (err u402))
(define-constant ERR_INVALID_AMOUNT (err u403))
(define-constant ERR_USER_NOT_FOUND (err u404))
(define-constant ERR_ALREADY_EXISTS (err u409))
(define-constant ERR_ESCROW_NOT_FOUND (err u410))
(define-constant ERR_ESCROW_LOCKED (err u411))
(define-constant ERR_INVALID_RECIPIENT (err u412))
(define-constant ERR_SELF_TRANSFER (err u413))
(define-constant MIN_CREDIT_PURCHASE u1000000) ;; 1 STX minimum
(define-constant MARKETPLACE_FEE_PERCENT u3) ;; 3% fee
(define-constant MAX_ESCROW_DURATION u2016) ;; ~2 weeks in blocks

;; Data Variables
(define-data-var total-credits-issued uint u0)
(define-data-var total-transactions uint u0)
(define-data-var marketplace-fees-collected uint u0)
(define-data-var escrow-counter uint u0)

;; Credit Exchange Rate (credits per STX)
(define-data-var credits-per-stx uint u1000000) ;; 1 STX = 1,000,000 credits

;; Data Maps
;; User credit balances
(define-map user-credits
  principal
  {
    balance: uint,
    total-earned: uint,
    total-spent: uint,
    last-activity: uint
  }
)

;; Transaction history
(define-map transaction-history
  uint ;; transaction-id
  {
    from: principal,
    to: principal,
    amount: uint,
    transaction-type: (string-ascii 20),
    block-height: uint,
    memo: (optional (string-utf8 200))
  }
)

;; Escrow system for print jobs
(define-map escrow-accounts
  uint ;; escrow-id
  {
    customer: principal,
    provider: principal,
    amount: uint,
    created-at: uint,
    expires-at: uint,
    is-locked: bool,
    is-released: bool,
    job-description: (string-utf8 200)
  }
)

;; User escrow tracking
(define-map user-escrows
  principal
  (list 50 uint)
)

;; Service provider profiles
(define-map service-providers
  principal
  {
    name: (string-utf8 100),
    rating: uint,
    total-jobs: uint,
    credits-earned: uint,
    is-active: bool,
    registration-height: uint
  }
)

;; Marketplace statistics
(define-map daily-stats
  uint ;; block height (day)
  {
    transactions: uint,
    volume: uint,
    active-users: uint
  }
)

;; Public Functions

;; Initialize user account
(define-public (initialize-user)
  (let 
    (
      (existing-user (map-get? user-credits tx-sender))
    )
    
    ;; Check if user already exists
    (asserts! (is-none existing-user) ERR_ALREADY_EXISTS)
    
    ;; Create user account
    (map-set user-credits tx-sender
      {
        balance: u0,
        total-earned: u0,
        total-spent: u0,
        last-activity: block-height
      }
    )
    
    ;; Initialize empty escrow list
    (map-set user-escrows tx-sender (list))
    
    (ok true)
  )
)

;; Purchase credits with STX
(define-public (purchase-credits (stx-amount uint))
  (let 
    (
      (credits-amount (* stx-amount (var-get credits-per-stx)))
      (user-data (default-to 
        {balance: u0, total-earned: u0, total-spent: u0, last-activity: u0}
        (map-get? user-credits tx-sender)))
      (transaction-id (+ (var-get total-transactions) u1))
    )
    
    ;; Validation
    (asserts! (>= stx-amount MIN_CREDIT_PURCHASE) ERR_INVALID_AMOUNT)
    
    ;; Transfer STX to contract
    (try! (stx-transfer? stx-amount tx-sender (as-contract tx-sender)))
    
    ;; Update user credits
    (map-set user-credits tx-sender
      (merge user-data 
        {
          balance: (+ (get balance user-data) credits-amount),
          total-earned: (+ (get total-earned user-data) credits-amount),
          last-activity: block-height
        }
      )
    )
    
    ;; Record transaction
    (map-set transaction-history transaction-id
      {
        from: tx-sender,
        to: (as-contract tx-sender),
        amount: credits-amount,
        transaction-type: "PURCHASE",
        block-height: block-height,
        memo: (some u"Credit purchase with STX")
      }
    )
    
    ;; Update global statistics
    (var-set total-credits-issued (+ (var-get total-credits-issued) credits-amount))
    (var-set total-transactions (+ (var-get total-transactions) u1))
    
    (ok credits-amount)
  )
)

;; Transfer credits between users
(define-public (transfer-credits (amount uint) (recipient principal) (memo (optional (string-utf8 200))))
  (let 
    (
      (sender-data (unwrap! (map-get? user-credits tx-sender) ERR_USER_NOT_FOUND))
      (recipient-data (default-to 
        {balance: u0, total-earned: u0, total-spent: u0, last-activity: u0}
        (map-get? user-credits recipient)))
      (transaction-id (+ (var-get total-transactions) u1))
    )
    
    ;; Validation
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (not (is-eq tx-sender recipient)) ERR_SELF_TRANSFER)
    (asserts! (>= (get balance sender-data) amount) ERR_INSUFFICIENT_CREDITS)
    
    ;; Update sender balance
    (map-set user-credits tx-sender
      (merge sender-data 
        {
          balance: (- (get balance sender-data) amount),
          total-spent: (+ (get total-spent sender-data) amount),
          last-activity: block-height
        }
      )
    )
    
    ;; Update recipient balance
    (map-set user-credits recipient
      (merge recipient-data 
        {
          balance: (+ (get balance recipient-data) amount),
          total-earned: (+ (get total-earned recipient-data) amount),
          last-activity: block-height
        }
      )
    )
    
    ;; Record transaction
    (map-set transaction-history transaction-id
      {
        from: tx-sender,
        to: recipient,
        amount: amount,
        transaction-type: "TRANSFER",
        block-height: block-height,
        memo: memo
      }
    )
    
    ;; Update global statistics
    (var-set total-transactions (+ (var-get total-transactions) u1))
    
    (ok amount)
  )
)

;; Create escrow for print job
(define-public (create-escrow 
    (provider principal)
    (amount uint)
    (duration-blocks uint)
    (job-description (string-utf8 200))
  )
  (let 
    (
      (escrow-id (+ (var-get escrow-counter) u1))
      (customer-data (unwrap! (map-get? user-credits tx-sender) ERR_USER_NOT_FOUND))
      (customer-escrows (default-to (list) (map-get? user-escrows tx-sender)))
    )
    
    ;; Validation
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (<= duration-blocks MAX_ESCROW_DURATION) ERR_INVALID_AMOUNT)
    (asserts! (>= (get balance customer-data) amount) ERR_INSUFFICIENT_CREDITS)
    (asserts! (not (is-eq tx-sender provider)) ERR_INVALID_RECIPIENT)
    
    ;; Deduct credits from customer
    (map-set user-credits tx-sender
      (merge customer-data 
        {
          balance: (- (get balance customer-data) amount),
          total-spent: (+ (get total-spent customer-data) amount),
          last-activity: block-height
        }
      )
    )
    
    ;; Create escrow account
    (map-set escrow-accounts escrow-id
      {
        customer: tx-sender,
        provider: provider,
        amount: amount,
        created-at: block-height,
        expires-at: (+ block-height duration-blocks),
        is-locked: true,
        is-released: false,
        job-description: job-description
      }
    )
    
    ;; Add to customer's escrow list
    (map-set user-escrows tx-sender
      (unwrap! (as-max-len? (append customer-escrows escrow-id) u50) ERR_INVALID_AMOUNT)
    )
    
    ;; Update counter
    (var-set escrow-counter escrow-id)
    
    (ok escrow-id)
  )
)

;; Release escrow payment to provider
(define-public (release-escrow (escrow-id uint))
  (let 
    (
      (escrow-data (unwrap! (map-get? escrow-accounts escrow-id) ERR_ESCROW_NOT_FOUND))
      (provider-data (default-to 
        {balance: u0, total-earned: u0, total-spent: u0, last-activity: u0}
        (map-get? user-credits (get provider escrow-data))))
      (marketplace-fee (/ (* (get amount escrow-data) MARKETPLACE_FEE_PERCENT) u100))
      (provider-amount (- (get amount escrow-data) marketplace-fee))
      (transaction-id (+ (var-get total-transactions) u1))
    )
    
    ;; Validation
    (asserts! (is-eq tx-sender (get customer escrow-data)) ERR_UNAUTHORIZED)
    (asserts! (get is-locked escrow-data) ERR_ESCROW_LOCKED)
    (asserts! (not (get is-released escrow-data)) ERR_ESCROW_LOCKED)
    
    ;; Update provider balance
    (map-set user-credits (get provider escrow-data)
      (merge provider-data 
        {
          balance: (+ (get balance provider-data) provider-amount),
          total-earned: (+ (get total-earned provider-data) provider-amount),
          last-activity: block-height
        }
      )
    )
    
    ;; Mark escrow as released
    (map-set escrow-accounts escrow-id
      (merge escrow-data 
        {
          is-locked: false,
          is-released: true
        }
      )
    )
    
    ;; Record transaction
    (map-set transaction-history transaction-id
      {
        from: (get customer escrow-data),
        to: (get provider escrow-data),
        amount: provider-amount,
        transaction-type: "ESCROW_RELEASE",
        block-height: block-height,
        memo: (some u"Print job payment released")
      }
    )
    
    ;; Update marketplace statistics
    (var-set marketplace-fees-collected (+ (var-get marketplace-fees-collected) marketplace-fee))
    (var-set total-transactions (+ (var-get total-transactions) u1))
    
    (ok provider-amount)
  )
)

;; Refund escrow to customer (if job failed or expired)
(define-public (refund-escrow (escrow-id uint))
  (let 
    (
      (escrow-data (unwrap! (map-get? escrow-accounts escrow-id) ERR_ESCROW_NOT_FOUND))
      (customer-data (unwrap! (map-get? user-credits (get customer escrow-data)) ERR_USER_NOT_FOUND))
    )
    
    ;; Validation - customer or provider can initiate refund
    (asserts! (or (is-eq tx-sender (get customer escrow-data))
                  (is-eq tx-sender (get provider escrow-data))) ERR_UNAUTHORIZED)
    (asserts! (get is-locked escrow-data) ERR_ESCROW_LOCKED)
    (asserts! (not (get is-released escrow-data)) ERR_ESCROW_LOCKED)
    ;; Allow refund if expired or both parties agree
    (asserts! (or (> block-height (get expires-at escrow-data))
                  (is-eq tx-sender (get provider escrow-data))) ERR_UNAUTHORIZED)
    
    ;; Refund to customer
    (map-set user-credits (get customer escrow-data)
      (merge customer-data 
        {
          balance: (+ (get balance customer-data) (get amount escrow-data)),
          last-activity: block-height
        }
      )
    )
    
    ;; Mark escrow as released (refunded)
    (map-set escrow-accounts escrow-id
      (merge escrow-data 
        {
          is-locked: false,
          is-released: true
        }
      )
    )
    
    (ok (get amount escrow-data))
  )
)

;; Register as service provider
(define-public (register-provider (name (string-utf8 100)))
  (let 
    (
      (existing-provider (map-get? service-providers tx-sender))
    )
    
    ;; Check if already registered
    (asserts! (is-none existing-provider) ERR_ALREADY_EXISTS)
    
    ;; Register provider
    (map-set service-providers tx-sender
      {
        name: name,
        rating: u500, ;; Start with neutral rating (0-1000 scale)
        total-jobs: u0,
        credits-earned: u0,
        is-active: true,
        registration-height: block-height
      }
    )
    
    (ok true)
  )
)

;; Read-only Functions

;; Get user credit balance and stats
(define-read-only (get-user-credits (user principal))
  (map-get? user-credits user)
)

;; Get transaction details
(define-read-only (get-transaction (transaction-id uint))
  (map-get? transaction-history transaction-id)
)

;; Get escrow details
(define-read-only (get-escrow-details (escrow-id uint))
  (map-get? escrow-accounts escrow-id)
)

;; Get user's escrow list
(define-read-only (get-user-escrows (user principal))
  (map-get? user-escrows user)
)

;; Get service provider profile
(define-read-only (get-provider-profile (provider principal))
  (map-get? service-providers provider)
)

;; Get marketplace statistics
(define-read-only (get-marketplace-stats)
  {
    total-credits-issued: (var-get total-credits-issued),
    total-transactions: (var-get total-transactions),
    marketplace-fees-collected: (var-get marketplace-fees-collected),
    credits-per-stx: (var-get credits-per-stx),
    active-escrows: (var-get escrow-counter)
  }
)

;; Check if user has sufficient credits
(define-read-only (has-sufficient-credits (user principal) (amount uint))
  (match (map-get? user-credits user)
    user-data (>= (get balance user-data) amount)
    false
  )
)

;; Calculate marketplace fee
(define-read-only (calculate-marketplace-fee (amount uint))
  (/ (* amount MARKETPLACE_FEE_PERCENT) u100)
)

;; Get exchange rate
(define-read-only (get-exchange-rate)
  (var-get credits-per-stx)
)

;; Calculate credits from STX
(define-read-only (calculate-credits-from-stx (stx-amount uint))
  (* stx-amount (var-get credits-per-stx))
)

;; Check escrow status
(define-read-only (is-escrow-expired (escrow-id uint))
  (match (map-get? escrow-accounts escrow-id)
    escrow-data (> block-height (get expires-at escrow-data))
    true
  )
)

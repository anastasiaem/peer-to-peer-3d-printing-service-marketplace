;; Quality Validator Smart Contract
;; Community-driven quality assessment system for 3D printing services
;; Features: validator registration, print job assessment, reputation scoring

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_INVALID_SCORE (err u402))
(define-constant ERR_INVALID_DATA (err u403))
(define-constant ERR_JOB_NOT_FOUND (err u404))
(define-constant ERR_VALIDATOR_NOT_FOUND (err u405))
(define-constant ERR_ALREADY_VALIDATED (err u409))
(define-constant ERR_ALREADY_EXISTS (err u410))
(define-constant ERR_INSUFFICIENT_REPUTATION (err u411))
(define-constant ERR_VALIDATION_EXPIRED (err u412))
(define-constant MIN_QUALITY_SCORE u0)
(define-constant MAX_QUALITY_SCORE u100)
(define-constant MIN_VALIDATOR_STAKE u10000000) ;; 10 credits minimum
(define-constant VALIDATION_WINDOW u2016) ;; ~2 weeks for validation
(define-constant REPUTATION_MULTIPLIER u10) ;; Reputation calculation factor

;; Data Variables
(define-data-var total-validators uint u0)
(define-data-var total-validations uint u0)
(define-data-var total-print-jobs uint u0)
(define-data-var validation-counter uint u0)

;; Quality Score Weights
(define-data-var print-accuracy-weight uint u30)
(define-data-var finish-quality-weight uint u25)
(define-data-var delivery-time-weight uint u20)
(define-data-var communication-weight uint u15)
(define-data-var packaging-weight uint u10)

;; Data Maps
;; Validator Registry
(define-map validators
  principal
  {
    validator-id: uint,
    name: (string-utf8 100),
    specialization: (string-utf8 50),
    reputation-score: uint,
    total-validations: uint,
    correct-validations: uint,
    stake-amount: uint,
    registration-height: uint,
    is-active: bool,
    last-validation: uint
  }
)

;; Print Job Registry
(define-map print-jobs
  uint ;; job-id
  {
    customer: principal,
    provider: principal,
    job-title: (string-utf8 100),
    description: (string-utf8 300),
    created-at: uint,
    validation-deadline: uint,
    total-validations: uint,
    average-score: uint,
    is-completed: bool,
    consensus-reached: bool
  }
)

;; Quality Assessments
(define-map quality-assessments
  {job-id: uint, validator: principal}
  {
    overall-score: uint,
    print-accuracy: uint,
    finish-quality: uint,
    delivery-time: uint,
    communication: uint,
    packaging: uint,
    comments: (string-utf8 500),
    validation-height: uint,
    is-verified: bool
  }
)

;; Validation Consensus Tracking
(define-map validation-consensus
  uint ;; job-id
  {
    total-score: uint,
    validator-count: uint,
    score-distribution: (list 10 uint),
    consensus-score: uint,
    is-finalized: bool
  }
)

;; Provider Reputation History
(define-map provider-reputation
  principal
  {
    current-score: uint,
    total-jobs: uint,
    score-history: (list 20 uint),
    last-updated: uint,
    reputation-trend: int
  }
)

;; Validator Performance Metrics
(define-map validator-metrics
  principal
  {
    accuracy-rate: uint,
    response-time: uint,
    consistency-score: uint,
    peer-rating: uint,
    total-rewards: uint,
    penalties: uint
  }
)

;; Validation Rewards Pool
(define-map validation-rewards
  uint ;; job-id
  {
    total-pool: uint,
    distributed: uint,
    validators: (list 10 principal),
    reward-per-validator: uint
  }
)

;; Dispute Resolution
(define-map quality-disputes
  uint ;; dispute-id
  {
    job-id: uint,
    disputing-party: principal,
    reason: (string-utf8 300),
    evidence: (string-utf8 500),
    status: uint,
    resolution: (optional (string-utf8 300)),
    created-at: uint
  }
)

(define-data-var dispute-counter uint u0)

;; Public Functions

;; Register as a quality validator
(define-public (register-validator 
    (name (string-utf8 100))
    (specialization (string-utf8 50))
    (stake-amount uint)
  )
  (let 
    (
      (validator-id (+ (var-get total-validators) u1))
      (existing-validator (map-get? validators tx-sender))
    )
    
    ;; Validation
    (asserts! (is-none existing-validator) ERR_ALREADY_EXISTS)
    (asserts! (>= stake-amount MIN_VALIDATOR_STAKE) ERR_INSUFFICIENT_REPUTATION)
    
    ;; Register validator
    (map-set validators tx-sender
      {
        validator-id: validator-id,
        name: name,
        specialization: specialization,
        reputation-score: u1000, ;; Start with neutral reputation
        total-validations: u0,
        correct-validations: u0,
        stake-amount: stake-amount,
        registration-height: block-height,
        is-active: true,
        last-validation: u0
      }
    )
    
    ;; Initialize validator metrics
    (map-set validator-metrics tx-sender
      {
        accuracy-rate: u100,
        response-time: u0,
        consistency-score: u100,
        peer-rating: u100,
        total-rewards: u0,
        penalties: u0
      }
    )
    
    ;; Update counter
    (var-set total-validators validator-id)
    
    (ok validator-id)
  )
)

;; Submit print job for quality validation
(define-public (submit-print-job 
    (provider principal)
    (job-title (string-utf8 100))
    (description (string-utf8 300))
  )
  (let 
    (
      (job-id (+ (var-get total-print-jobs) u1))
    )
    
    ;; Create print job entry
    (map-set print-jobs job-id
      {
        customer: tx-sender,
        provider: provider,
        job-title: job-title,
        description: description,
        created-at: block-height,
        validation-deadline: (+ block-height VALIDATION_WINDOW),
        total-validations: u0,
        average-score: u0,
        is-completed: false,
        consensus-reached: false
      }
    )
    
    ;; Initialize consensus tracking
    (map-set validation-consensus job-id
      {
        total-score: u0,
        validator-count: u0,
        score-distribution: (list u0 u0 u0 u0 u0 u0 u0 u0 u0 u0),
        consensus-score: u0,
        is-finalized: false
      }
    )
    
    ;; Update counter
    (var-set total-print-jobs job-id)
    
    (ok job-id)
  )
)

;; Submit quality assessment for a print job
(define-public (submit-quality-assessment
    (job-id uint)
    (print-accuracy uint)
    (finish-quality uint)
    (delivery-time uint)
    (communication uint)
    (packaging uint)
    (comments (string-utf8 500))
  )
  (let 
    (
      (job-data (unwrap! (map-get? print-jobs job-id) ERR_JOB_NOT_FOUND))
      (validator-data (unwrap! (map-get? validators tx-sender) ERR_VALIDATOR_NOT_FOUND))
      (existing-assessment (map-get? quality-assessments {job-id: job-id, validator: tx-sender}))
      (overall-score (calculate-overall-score print-accuracy finish-quality delivery-time communication packaging))
      (consensus-data (unwrap! (map-get? validation-consensus job-id) ERR_JOB_NOT_FOUND))
    )
    
    ;; Validation
    (asserts! (get is-active validator-data) ERR_UNAUTHORIZED)
    (asserts! (is-none existing-assessment) ERR_ALREADY_VALIDATED)
    (asserts! (< block-height (get validation-deadline job-data)) ERR_VALIDATION_EXPIRED)
    (asserts! (and (<= print-accuracy MAX_QUALITY_SCORE) (>= print-accuracy MIN_QUALITY_SCORE)) ERR_INVALID_SCORE)
    (asserts! (and (<= finish-quality MAX_QUALITY_SCORE) (>= finish-quality MIN_QUALITY_SCORE)) ERR_INVALID_SCORE)
    (asserts! (and (<= delivery-time MAX_QUALITY_SCORE) (>= delivery-time MIN_QUALITY_SCORE)) ERR_INVALID_SCORE)
    (asserts! (and (<= communication MAX_QUALITY_SCORE) (>= communication MIN_QUALITY_SCORE)) ERR_INVALID_SCORE)
    (asserts! (and (<= packaging MAX_QUALITY_SCORE) (>= packaging MIN_QUALITY_SCORE)) ERR_INVALID_SCORE)
    
    ;; Store quality assessment
    (map-set quality-assessments {job-id: job-id, validator: tx-sender}
      {
        overall-score: overall-score,
        print-accuracy: print-accuracy,
        finish-quality: finish-quality,
        delivery-time: delivery-time,
        communication: communication,
        packaging: packaging,
        comments: comments,
        validation-height: block-height,
        is-verified: false
      }
    )
    
    ;; Update consensus tracking
    (map-set validation-consensus job-id
      (merge consensus-data
        {
          total-score: (+ (get total-score consensus-data) overall-score),
          validator-count: (+ (get validator-count consensus-data) u1)
        }
      )
    )
    
    ;; Update job validation count
    (map-set print-jobs job-id
      (merge job-data
        {
          total-validations: (+ (get total-validations job-data) u1)
        }
      )
    )
    
    ;; Update validator stats
    (map-set validators tx-sender
      (merge validator-data
        {
          total-validations: (+ (get total-validations validator-data) u1),
          last-validation: block-height
        }
      )
    )
    
    ;; Check if consensus is reached and finalize if needed
    (if (>= (+ (get validator-count consensus-data) u1) u3) ;; Require at least 3 validators
      (try! (finalize-quality-assessment job-id))
      (ok true)
    )
    
    (var-set total-validations (+ (var-get total-validations) u1))
    (ok overall-score)
  )
)

;; Finalize quality assessment (internal function)
(define-private (finalize-quality-assessment (job-id uint))
  (let 
    (
      (job-data (unwrap! (map-get? print-jobs job-id) ERR_JOB_NOT_FOUND))
      (consensus-data (unwrap! (map-get? validation-consensus job-id) ERR_JOB_NOT_FOUND))
      (average-score (/ (get total-score consensus-data) (get validator-count consensus-data)))
      (provider-data (default-to 
        {current-score: u500, total-jobs: u0, score-history: (list), last-updated: u0, reputation-trend: 0}
        (map-get? provider-reputation (get provider job-data))))
    )
    
    ;; Update job status
    (map-set print-jobs job-id
      (merge job-data
        {
          average-score: average-score,
          is-completed: true,
          consensus-reached: true
        }
      )
    )
    
    ;; Update consensus data
    (map-set validation-consensus job-id
      (merge consensus-data
        {
          consensus-score: average-score,
          is-finalized: true
        }
      )
    )
    
    ;; Update provider reputation
    (let 
      (
        (new-score-history (unwrap! (as-max-len? (append (get score-history provider-data) average-score) u20)
                                   average-score))
        (new-total-jobs (+ (get total-jobs provider-data) u1))
        (weighted-score (/ (+ (* (get current-score provider-data) (get total-jobs provider-data)) average-score)
                          new-total-jobs))
      )
      
      (map-set provider-reputation (get provider job-data)
        {
          current-score: weighted-score,
          total-jobs: new-total-jobs,
          score-history: new-score-history,
          last-updated: block-height,
          reputation-trend: (- (to-int weighted-score) (to-int (get current-score provider-data)))
        }
      )
    )
    
    (ok true)
  )
)

;; Calculate overall quality score (internal function)
(define-private (calculate-overall-score 
    (print-accuracy uint)
    (finish-quality uint)
    (delivery-time uint)
    (communication uint)
    (packaging uint)
  )
  (/ (+ (* print-accuracy (var-get print-accuracy-weight))
        (* finish-quality (var-get finish-quality-weight))
        (* delivery-time (var-get delivery-time-weight))
        (* communication (var-get communication-weight))
        (* packaging (var-get packaging-weight))
     ) u100
  )
)

;; Update validator reputation based on consensus accuracy
(define-public (update-validator-reputation (validator principal) (accuracy-score uint))
  (let 
    (
      (validator-data (unwrap! (map-get? validators validator) ERR_VALIDATOR_NOT_FOUND))
      (metrics-data (unwrap! (map-get? validator-metrics validator) ERR_VALIDATOR_NOT_FOUND))
    )
    
    ;; Only contract owner can update reputation (called after consensus)
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    ;; Update validator reputation
    (let 
      (
        (new-reputation (/ (+ (* (get reputation-score validator-data) (get total-validations validator-data))
                              accuracy-score)
                          (+ (get total-validations validator-data) u1)))
      )
      
      (map-set validators validator
        (merge validator-data
          {
            reputation-score: new-reputation,
            correct-validations: (if (>= accuracy-score u80)
                                   (+ (get correct-validations validator-data) u1)
                                   (get correct-validations validator-data))
          }
        )
      )
      
      ;; Update metrics
      (map-set validator-metrics validator
        (merge metrics-data
          {
            accuracy-rate: (/ (* (get correct-validations validator-data) u100)
                             (get total-validations validator-data))
          }
        )
      )
    )
    
    (ok true)
  )
)

;; File quality dispute
(define-public (file-quality-dispute
    (job-id uint)
    (reason (string-utf8 300))
    (evidence (string-utf8 500))
  )
  (let 
    (
      (job-data (unwrap! (map-get? print-jobs job-id) ERR_JOB_NOT_FOUND))
      (dispute-id (+ (var-get dispute-counter) u1))
    )
    
    ;; Only customer or provider can file dispute
    (asserts! (or (is-eq tx-sender (get customer job-data))
                  (is-eq tx-sender (get provider job-data))) ERR_UNAUTHORIZED)
    
    ;; Create dispute record
    (map-set quality-disputes dispute-id
      {
        job-id: job-id,
        disputing-party: tx-sender,
        reason: reason,
        evidence: evidence,
        status: u1, ;; 1 = Open, 2 = Under Review, 3 = Resolved
        resolution: none,
        created-at: block-height
      }
    )
    
    (var-set dispute-counter dispute-id)
    (ok dispute-id)
  )
)

;; Read-only Functions

;; Get validator profile
(define-read-only (get-validator-profile (validator principal))
  (map-get? validators validator)
)

;; Get validator metrics
(define-read-only (get-validator-metrics (validator principal))
  (map-get? validator-metrics validator)
)

;; Get print job details
(define-read-only (get-print-job (job-id uint))
  (map-get? print-jobs job-id)
)

;; Get quality assessment
(define-read-only (get-quality-assessment (job-id uint) (validator principal))
  (map-get? quality-assessments {job-id: job-id, validator: validator})
)

;; Get validation consensus
(define-read-only (get-validation-consensus (job-id uint))
  (map-get? validation-consensus job-id)
)

;; Get provider reputation
(define-read-only (get-provider-reputation (provider principal))
  (map-get? provider-reputation provider)
)

;; Get quality dispute
(define-read-only (get-quality-dispute (dispute-id uint))
  (map-get? quality-disputes dispute-id)
)

;; Get marketplace quality statistics
(define-read-only (get-quality-stats)
  {
    total-validators: (var-get total-validators),
    total-validations: (var-get total-validations),
    total-print-jobs: (var-get total-print-jobs),
    validation-counter: (var-get validation-counter)
  }
)

;; Check if validator is eligible for job
(define-read-only (is-validator-eligible (validator principal) (min-reputation uint))
  (match (map-get? validators validator)
    validator-data (and (get is-active validator-data)
                       (>= (get reputation-score validator-data) min-reputation))
    false
  )
)

;; Calculate validator reward for assessment
(define-read-only (calculate-validator-reward (job-id uint) (base-reward uint))
  (match (map-get? validation-consensus job-id)
    consensus-data (/ base-reward (get validator-count consensus-data))
    u0
  )
)

;; Get top validators by reputation
(define-read-only (get-validator-reputation-rank (validator principal))
  (match (map-get? validators validator)
    validator-data (get reputation-score validator-data)
    u0
  )
)

;; title: ai-reputation-index
;; version: 1.0.0
;; summary: AI Reputation Index - Transparent AI model performance ranking system
;; description: A comprehensive smart contract for tracking and ranking AI model performance with reputation scoring

;; Error codes
(define-constant ERR-NOT-FOUND (err u404))
(define-constant ERR-UNAUTHORIZED (err u401))
(define-constant ERR-INVALID-INPUT (err u400))
(define-constant ERR-ALREADY-EXISTS (err u409))
(define-constant ERR-INSUFFICIENT-BALANCE (err u402))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MAX-DESCRIPTION-LENGTH u500)
(define-constant MAX-NAME-LENGTH u100)
(define-constant MIN-EVALUATION-SCORE u0)
(define-constant MAX-EVALUATION-SCORE u100)
(define-constant EVALUATION-FEE u1000000) ;; 1 STX in microSTX

;; Data variables
(define-data-var next-model-id uint u1)
(define-data-var next-evaluation-id uint u1)
(define-data-var total-models uint u0)
(define-data-var total-evaluations uint u0)

;; Data maps for AI models
(define-map ai-models
  uint
  {
    name: (string-ascii 100),
    description: (string-ascii 500),
    category: (string-ascii 50),
    creator: principal,
    created-at: uint,
    total-evaluations: uint,
    average-accuracy: uint,
    average-performance: uint,
    average-satisfaction: uint,
    reputation-score: uint,
    is-active: bool
  }
)

;; Data maps for evaluations
(define-map evaluations
  uint
  {
    model-id: uint,
    evaluator: principal,
    accuracy-score: uint,
    performance-score: uint,
    satisfaction-score: uint,
    timestamp: uint,
    weight: uint
  }
)

;; Data maps for evaluator statistics
(define-map evaluator-stats
  principal
  {
    total-evaluations: uint,
    reputation: uint,
    last-evaluation: uint
  }
)

;; Data maps for model rankings
(define-map model-rankings
  uint
  {
    rank: uint,
    score: uint,
    last-updated: uint
  }
)

;; Data maps for category leaders
(define-map category-leaders
  (string-ascii 50)
  {
    top-model-id: uint,
    top-score: uint,
    last-updated: uint
  }
)

;; Private helper functions

;; Calculate weighted reputation score based on multiple factors
(define-private (calculate-reputation-score (accuracy uint) (performance uint) (satisfaction uint) (eval-count uint))
  (let (
    (accuracy-weight u40)
    (performance-weight u30)
    (satisfaction-weight u20)
    (frequency-weight u10)
    (frequency-score (if (> eval-count u10) u100 (* eval-count u10)))
  )
    (/ (+ 
         (* accuracy accuracy-weight)
         (* performance performance-weight)
         (* satisfaction satisfaction-weight)
         (* frequency-score frequency-weight)
       ) u100)
  )
)

;; Validate evaluation scores are within acceptable range
(define-private (is-valid-score (score uint))
  (and (>= score MIN-EVALUATION-SCORE) (<= score MAX-EVALUATION-SCORE))
)

;; Update model statistics after receiving a new evaluation
(define-private (update-model-stats (model-id uint) (accuracy uint) (performance uint) (satisfaction uint))
  (match (map-get? ai-models model-id)
    model-data
    (let (
      (current-evals (get total-evaluations model-data))
      (new-eval-count (+ current-evals u1))
      (new-avg-accuracy (/ (+ (* (get average-accuracy model-data) current-evals) accuracy) new-eval-count))
      (new-avg-performance (/ (+ (* (get average-performance model-data) current-evals) performance) new-eval-count))
      (new-avg-satisfaction (/ (+ (* (get average-satisfaction model-data) current-evals) satisfaction) new-eval-count))
      (new-reputation (calculate-reputation-score new-avg-accuracy new-avg-performance new-avg-satisfaction new-eval-count))
    )
      (map-set ai-models model-id
        (merge model-data {
          total-evaluations: new-eval-count,
          average-accuracy: new-avg-accuracy,
          average-performance: new-avg-performance,
          average-satisfaction: new-avg-satisfaction,
          reputation-score: new-reputation
        })
      )
    )
    false
  )
)

;; Update evaluator statistics and reputation
(define-private (update-evaluator-stats (evaluator principal))
  (let (
    (current-stats (default-to 
      { total-evaluations: u0, reputation: u50, last-evaluation: u0 }
      (map-get? evaluator-stats evaluator)
    ))
    (new-total (+ (get total-evaluations current-stats) u1))
    (reputation-boost (if (< new-total u10) u1 u0))
    (new-reputation (+ (get reputation current-stats) reputation-boost))
  )
    (map-set evaluator-stats evaluator {
      total-evaluations: new-total,
      reputation: (if (> new-reputation u100) u100 new-reputation),
      last-evaluation: stacks-block-height
    })
  )
)

;; Validate model name and description inputs
(define-private (is-valid-model-data (name (string-ascii 100)) (description (string-ascii 500)))
  (and 
    (> (len name) u0)
    (<= (len name) MAX-NAME-LENGTH)
    (<= (len description) MAX-DESCRIPTION-LENGTH)
  )
)

;; Check if evaluator has sufficient reputation to submit evaluations
(define-private (has-evaluation-permission (evaluator principal))
  (let (
    (evaluator-data (map-get? evaluator-stats evaluator))
  )
    (match evaluator-data
      stats (>= (get reputation stats) u10)
      true ;; New evaluators are allowed
    )
  )
)

;; Public functions

;; Register a new AI model in the system
(define-public (register-model (name (string-ascii 100)) (description (string-ascii 500)) (category (string-ascii 50)))
  (let (
    (model-id (var-get next-model-id))
  )
    (asserts! (is-valid-model-data name description) ERR-INVALID-INPUT)
    
    (map-set ai-models model-id {
      name: name,
      description: description,
      category: category,
      creator: tx-sender,
      created-at: stacks-block-height,
      total-evaluations: u0,
      average-accuracy: u0,
      average-performance: u0,
      average-satisfaction: u0,
      reputation-score: u0,
      is-active: true
    })
    
    (var-set next-model-id (+ model-id u1))
    (var-set total-models (+ (var-get total-models) u1))
    
    (ok model-id)
  )
)

;; Submit a comprehensive evaluation for an AI model
(define-public (submit-evaluation (model-id uint) (accuracy uint) (performance uint) (satisfaction uint))
  (let (
    (evaluation-id (var-get next-evaluation-id))
    (evaluator-rep (default-to u50 (get reputation (map-get? evaluator-stats tx-sender))))
    (weight (/ evaluator-rep u10))
  )
    ;; Validate inputs and permissions
    (asserts! (is-some (map-get? ai-models model-id)) ERR-NOT-FOUND)
    (asserts! (is-valid-score accuracy) ERR-INVALID-INPUT)
    (asserts! (is-valid-score performance) ERR-INVALID-INPUT)
    (asserts! (is-valid-score satisfaction) ERR-INVALID-INPUT)
    (asserts! (has-evaluation-permission tx-sender) ERR-UNAUTHORIZED)
    
    ;; Store the evaluation data
    (map-set evaluations evaluation-id {
      model-id: model-id,
      evaluator: tx-sender,
      accuracy-score: accuracy,
      performance-score: performance,
      satisfaction-score: satisfaction,
      timestamp: stacks-block-height,
      weight: weight
    })
    
    ;; Update model statistics with new evaluation
    (update-model-stats model-id accuracy performance satisfaction)
    
    ;; Update evaluator statistics and reputation
    (update-evaluator-stats tx-sender)
    
    ;; Update global counters
    (var-set next-evaluation-id (+ evaluation-id u1))
    (var-set total-evaluations (+ (var-get total-evaluations) u1))
    
    (ok evaluation-id)
  )
)

;; Update model metadata (restricted to model creator)
(define-public (update-model-metadata (model-id uint) (description (string-ascii 500)))
  (match (map-get? ai-models model-id)
    model-data
    (begin
      (asserts! (is-eq tx-sender (get creator model-data)) ERR-UNAUTHORIZED)
      (asserts! (<= (len description) MAX-DESCRIPTION-LENGTH) ERR-INVALID-INPUT)
      
      (map-set ai-models model-id
        (merge model-data { description: description })
      )
      (ok true)
    )
    ERR-NOT-FOUND
  )
)

;; Toggle model active status (restricted to model creator)
(define-public (toggle-model-status (model-id uint))
  (match (map-get? ai-models model-id)
    model-data
    (begin
      (asserts! (is-eq tx-sender (get creator model-data)) ERR-UNAUTHORIZED)
      
      (map-set ai-models model-id
        (merge model-data { is-active: (not (get is-active model-data)) })
      )
      (ok (not (get is-active model-data)))
    )
    ERR-NOT-FOUND
  )
)

;; Read-only functions for querying data

;; Get comprehensive model information
(define-read-only (get-model-info (model-id uint))
  (map-get? ai-models model-id)
)

;; Get detailed evaluation information
(define-read-only (get-evaluation-info (evaluation-id uint))
  (map-get? evaluations evaluation-id)
)

;; Get evaluator statistics and reputation
(define-read-only (get-evaluator-stats (evaluator principal))
  (map-get? evaluator-stats evaluator)
)

;; Get model ranking information for leaderboard
(define-read-only (get-model-ranking (model-id uint))
  (match (map-get? ai-models model-id)
    model-data
    (some {
      model-id: model-id,
      name: (get name model-data),
      reputation-score: (get reputation-score model-data),
      total-evaluations: (get total-evaluations model-data),
      category: (get category model-data),
      is-active: (get is-active model-data)
    })
    none
  )
)

;; Get contract-wide statistics
(define-read-only (get-contract-stats)
  {
    total-models: (var-get total-models),
    total-evaluations: (var-get total-evaluations),
    next-model-id: (var-get next-model-id),
    next-evaluation-id: (var-get next-evaluation-id)
  }
)

;; Get category leader information
(define-read-only (get-category-leader (category (string-ascii 50)))
  (map-get? category-leaders category)
)

;; Check if a model exists and is active
(define-read-only (is-model-active (model-id uint))
  (match (map-get? ai-models model-id)
    model-data (get is-active model-data)
    false
  )
)

;; Get simplified leaderboard information
(define-read-only (get-leaderboard-info)
  (ok "Query individual models using get-model-ranking for comprehensive leaderboard data")
)

;; Validate if user can submit evaluations
(define-read-only (can-evaluate (evaluator principal))
  (has-evaluation-permission evaluator)
)


;; Progress Inflation Normalizer
;; Turns 1% progress into a credible path to done

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-invalid-progress (err u102))
(define-constant err-invalid-estimate (err u103))
(define-constant err-task-complete (err u104))
(define-constant err-unauthorized (err u105))

;; Data vars
(define-data-var task-counter uint u0)
(define-data-var global-inflation-threshold uint u150) ;; 150% = high inflation

;; Data maps
(define-map tasks
  { task-id: uint }
  {
    owner: principal,
    title: (string-ascii 100),
    reported-progress: uint,
    actual-effort-spent: uint,
    initial-estimate: uint,
    normalized-progress: uint,
    credible-completion-blocks: uint,
    inflation-factor: uint,
    is-complete: bool,
    created-at: uint,
    updated-at: uint
  }
)

(define-map task-history
  { task-id: uint, update-index: uint }
  {
    reported-progress: uint,
    normalized-progress: uint,
    timestamp: uint,
    notes: (string-ascii 200)
  }
)

(define-map task-update-counts
  { task-id: uint }
  { count: uint }
)

;; Private functions
(define-private (calculate-inflation-factor (reported uint) (actual uint))
  (if (is-eq actual u0)
    u100
    (/ (* reported u100) actual)
  )
)

(define-private (calculate-normalized-progress (reported uint) (inflation uint))
  (if (is-eq inflation u0)
    reported
    (/ (* reported u100) inflation)
  )
)

(define-private (calculate-credible-completion (current-progress uint) (effort-spent uint))
  (if (is-eq current-progress u0)
    effort-spent
    (let (
      (remaining-progress (- u100 current-progress))
      (blocks-per-percent (/ effort-spent current-progress))
    )
      (* remaining-progress blocks-per-percent)
    )
  )
)

(define-private (is-inflated (inflation-factor uint))
  (> inflation-factor (var-get global-inflation-threshold))
)

;; Read-only functions
(define-read-only (get-task (task-id uint))
  (ok (map-get? tasks { task-id: task-id }))
)

(define-read-only (get-task-history (task-id uint) (update-index uint))
  (ok (map-get? task-history { task-id: task-id, update-index: update-index }))
)

(define-read-only (get-update-count (task-id uint))
  (default-to 
    { count: u0 }
    (map-get? task-update-counts { task-id: task-id })
  )
)

(define-read-only (get-inflation-threshold)
  (ok (var-get global-inflation-threshold))
)

(define-read-only (get-task-counter)
  (ok (var-get task-counter))
)

(define-read-only (calculate-realistic-timeline (task-id uint))
  (let (
    (task-data (unwrap! (map-get? tasks { task-id: task-id }) err-not-found))
    (normalized (get normalized-progress task-data))
    (effort (get actual-effort-spent task-data))
  )
    (ok {
      current-progress: normalized,
      estimated-remaining-blocks: (calculate-credible-completion normalized effort),
      is-on-track: (not (is-inflated (get inflation-factor task-data)))
    })
  )
)

;; Public functions
(define-public (create-task (title (string-ascii 100)) (initial-estimate uint))
  (let (
    (new-task-id (+ (var-get task-counter) u1))
  )
    (asserts! (> initial-estimate u0) err-invalid-estimate)
    (map-set tasks
      { task-id: new-task-id }
      {
        owner: tx-sender,
        title: title,
        reported-progress: u0,
        actual-effort-spent: u0,
        initial-estimate: initial-estimate,
        normalized-progress: u0,
        credible-completion-blocks: initial-estimate,
        inflation-factor: u100,
        is-complete: false,
        created-at: stacks-block-height,
        updated-at: stacks-block-height
      }
    )
    (var-set task-counter new-task-id)
    (ok new-task-id)
  )
)

(define-public (report-progress 
  (task-id uint) 
  (reported-progress uint) 
  (effort-spent uint)
  (notes (string-ascii 200))
)
  (let (
    (task-data (unwrap! (map-get? tasks { task-id: task-id }) err-not-found))
    (current-count (get count (get-update-count task-id)))
    (new-count (+ current-count u1))
    (inflation (calculate-inflation-factor reported-progress effort-spent))
    (normalized (calculate-normalized-progress reported-progress inflation))
    (credible-blocks (calculate-credible-completion normalized effort-spent))
  )
    (asserts! (is-eq tx-sender (get owner task-data)) err-unauthorized)
    (asserts! (not (get is-complete task-data)) err-task-complete)
    (asserts! (<= reported-progress u100) err-invalid-progress)
    (asserts! (> effort-spent u0) err-invalid-estimate)
    
    ;; Update task
    (map-set tasks
      { task-id: task-id }
      (merge task-data {
        reported-progress: reported-progress,
        actual-effort-spent: effort-spent,
        normalized-progress: normalized,
        credible-completion-blocks: credible-blocks,
        inflation-factor: inflation,
        is-complete: (is-eq normalized u100),
        updated-at: stacks-block-height
      })
    )
    
    ;; Record history
    (map-set task-history
      { task-id: task-id, update-index: new-count }
      {
        reported-progress: reported-progress,
        normalized-progress: normalized,
        timestamp: stacks-block-height,
        notes: notes
      }
    )
    
    ;; Update counter
    (map-set task-update-counts
      { task-id: task-id }
      { count: new-count }
    )
    
    (ok {
      normalized-progress: normalized,
      inflation-factor: inflation,
      is-inflated: (is-inflated inflation),
      credible-completion: credible-blocks
    })
  )
)

(define-public (mark-complete (task-id uint))
  (let (
    (task-data (unwrap! (map-get? tasks { task-id: task-id }) err-not-found))
  )
    (asserts! (is-eq tx-sender (get owner task-data)) err-unauthorized)
    (map-set tasks
      { task-id: task-id }
      (merge task-data {
        is-complete: true,
        normalized-progress: u100,
        updated-at: stacks-block-height
      })
    )
    (ok true)
  )
)

(define-public (update-inflation-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set global-inflation-threshold new-threshold)
    (ok true)
  )
)

;; title: progress-inflation-normalizer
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


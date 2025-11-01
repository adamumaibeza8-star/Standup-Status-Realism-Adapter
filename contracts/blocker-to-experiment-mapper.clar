;; Blocker to Experiment Mapper
;; Reframes stuck tasks as measurable experiments with next steps

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-status (err u203))
(define-constant err-already-resolved (err u204))
(define-constant err-invalid-input (err u205))

;; Status codes
(define-constant status-open u1)
(define-constant status-in-progress u2)
(define-constant status-testing u3)
(define-constant status-resolved u4)
(define-constant status-failed u5)

;; Data vars
(define-data-var blocker-counter uint u0)
(define-data-var experiment-counter uint u0)

;; Data maps
(define-map blockers
  { blocker-id: uint }
  {
    reporter: principal,
    task-name: (string-ascii 100),
    description: (string-ascii 500),
    impact-level: uint,
    status: uint,
    experiment-count: uint,
    is-resolved: bool,
    created-at: uint,
    updated-at: uint
  }
)

(define-map experiments
  { experiment-id: uint }
  {
    blocker-id: uint,
    owner: principal,
    hypothesis: (string-ascii 300),
    success-criteria: (string-ascii 300),
    next-steps: (string-ascii 300),
    status: uint,
    result: (string-ascii 500),
    effort-estimate: uint,
    actual-effort: uint,
    created-at: uint,
    updated-at: uint
  }
)

(define-map blocker-experiments
  { blocker-id: uint, experiment-index: uint }
  { experiment-id: uint }
)

(define-map experiment-notes
  { experiment-id: uint, note-index: uint }
  {
    author: principal,
    content: (string-ascii 400),
    timestamp: uint
  }
)

(define-map experiment-note-counts
  { experiment-id: uint }
  { count: uint }
)

;; Private functions
(define-private (is-valid-status (status uint))
  (or 
    (is-eq status status-open)
    (or
      (is-eq status status-in-progress)
      (or
        (is-eq status status-testing)
        (or
          (is-eq status status-resolved)
          (is-eq status status-failed)
        )
      )
    )
  )
)

(define-private (can-update-blocker (blocker-data (tuple 
    (reporter principal)
    (task-name (string-ascii 100))
    (description (string-ascii 500))
    (impact-level uint)
    (status uint)
    (experiment-count uint)
    (is-resolved bool)
    (created-at uint)
    (updated-at uint)
  )))
  (or 
    (is-eq tx-sender (get reporter blocker-data))
    (is-eq tx-sender contract-owner)
  )
)

;; Read-only functions
(define-read-only (get-blocker (blocker-id uint))
  (ok (map-get? blockers { blocker-id: blocker-id }))
)

(define-read-only (get-experiment (experiment-id uint))
  (ok (map-get? experiments { experiment-id: experiment-id }))
)

(define-read-only (get-blocker-experiment (blocker-id uint) (experiment-index uint))
  (ok (map-get? blocker-experiments { blocker-id: blocker-id, experiment-index: experiment-index }))
)

(define-read-only (get-experiment-note (experiment-id uint) (note-index uint))
  (ok (map-get? experiment-notes { experiment-id: experiment-id, note-index: note-index }))
)

(define-read-only (get-note-count (experiment-id uint))
  (default-to
    { count: u0 }
    (map-get? experiment-note-counts { experiment-id: experiment-id })
  )
)

(define-read-only (get-blocker-counter)
  (ok (var-get blocker-counter))
)

(define-read-only (get-experiment-counter)
  (ok (var-get experiment-counter))
)

(define-read-only (get-blocker-details (blocker-id uint))
  (let (
    (blocker-data (unwrap! (map-get? blockers { blocker-id: blocker-id }) err-not-found))
  )
    (ok {
      blocker: blocker-data,
      experiment-count: (get experiment-count blocker-data),
      is-active: (not (get is-resolved blocker-data))
    })
  )
)

;; Public functions
(define-public (report-blocker 
  (task-name (string-ascii 100))
  (description (string-ascii 500))
  (impact-level uint)
)
  (let (
    (new-blocker-id (+ (var-get blocker-counter) u1))
  )
    (asserts! (and (>= impact-level u1) (<= impact-level u5)) err-invalid-input)
    (asserts! (> (len task-name) u0) err-invalid-input)
    (asserts! (> (len description) u0) err-invalid-input)
    
    (map-set blockers
      { blocker-id: new-blocker-id }
      {
        reporter: tx-sender,
        task-name: task-name,
        description: description,
        impact-level: impact-level,
        status: status-open,
        experiment-count: u0,
        is-resolved: false,
        created-at: stacks-block-height,
        updated-at: stacks-block-height
      }
    )
    
    (var-set blocker-counter new-blocker-id)
    (ok new-blocker-id)
  )
)

(define-public (create-experiment
  (blocker-id uint)
  (hypothesis (string-ascii 300))
  (success-criteria (string-ascii 300))
  (next-steps (string-ascii 300))
  (effort-estimate uint)
)
  (let (
    (blocker-data (unwrap! (map-get? blockers { blocker-id: blocker-id }) err-not-found))
    (new-experiment-id (+ (var-get experiment-counter) u1))
    (new-exp-count (+ (get experiment-count blocker-data) u1))
  )
    (asserts! (not (get is-resolved blocker-data)) err-already-resolved)
    (asserts! (> (len hypothesis) u0) err-invalid-input)
    (asserts! (> (len success-criteria) u0) err-invalid-input)
    (asserts! (> (len next-steps) u0) err-invalid-input)
    (asserts! (> effort-estimate u0) err-invalid-input)
    
    ;; Create experiment
    (map-set experiments
      { experiment-id: new-experiment-id }
      {
        blocker-id: blocker-id,
        owner: tx-sender,
        hypothesis: hypothesis,
        success-criteria: success-criteria,
        next-steps: next-steps,
        status: status-in-progress,
        result: "",
        effort-estimate: effort-estimate,
        actual-effort: u0,
        created-at: stacks-block-height,
        updated-at: stacks-block-height
      }
    )
    
    ;; Link experiment to blocker
    (map-set blocker-experiments
      { blocker-id: blocker-id, experiment-index: new-exp-count }
      { experiment-id: new-experiment-id }
    )
    
    ;; Update blocker
    (map-set blockers
      { blocker-id: blocker-id }
      (merge blocker-data {
        experiment-count: new-exp-count,
        status: status-in-progress,
        updated-at: stacks-block-height
      })
    )
    
    (var-set experiment-counter new-experiment-id)
    (ok new-experiment-id)
  )
)

(define-public (update-experiment-status
  (experiment-id uint)
  (new-status uint)
  (result (string-ascii 500))
  (actual-effort uint)
)
  (let (
    (exp-data (unwrap! (map-get? experiments { experiment-id: experiment-id }) err-not-found))
  )
    (asserts! (is-eq tx-sender (get owner exp-data)) err-unauthorized)
    (asserts! (is-valid-status new-status) err-invalid-status)
    (asserts! (> actual-effort u0) err-invalid-input)
    
    (map-set experiments
      { experiment-id: experiment-id }
      (merge exp-data {
        status: new-status,
        result: result,
        actual-effort: actual-effort,
        updated-at: stacks-block-height
      })
    )
    
    (ok true)
  )
)

(define-public (add-experiment-note
  (experiment-id uint)
  (content (string-ascii 400))
)
  (let (
    (exp-data (unwrap! (map-get? experiments { experiment-id: experiment-id }) err-not-found))
    (current-count (get count (get-note-count experiment-id)))
    (new-count (+ current-count u1))
  )
    (asserts! (> (len content) u0) err-invalid-input)
    
    (map-set experiment-notes
      { experiment-id: experiment-id, note-index: new-count }
      {
        author: tx-sender,
        content: content,
        timestamp: stacks-block-height
      }
    )
    
    (map-set experiment-note-counts
      { experiment-id: experiment-id }
      { count: new-count }
    )
    
    (ok new-count)
  )
)

(define-public (resolve-blocker (blocker-id uint) (resolution-notes (string-ascii 500)))
  (let (
    (blocker-data (unwrap! (map-get? blockers { blocker-id: blocker-id }) err-not-found))
  )
    (asserts! (can-update-blocker blocker-data) err-unauthorized)
    (asserts! (not (get is-resolved blocker-data)) err-already-resolved)
    
    (map-set blockers
      { blocker-id: blocker-id }
      (merge blocker-data {
        status: status-resolved,
        is-resolved: true,
        updated-at: stacks-block-height
      })
    )
    
    (ok true)
  )
)

(define-public (update-blocker-status (blocker-id uint) (new-status uint))
  (let (
    (blocker-data (unwrap! (map-get? blockers { blocker-id: blocker-id }) err-not-found))
  )
    (asserts! (can-update-blocker blocker-data) err-unauthorized)
    (asserts! (is-valid-status new-status) err-invalid-status)
    
    (map-set blockers
      { blocker-id: blocker-id }
      (merge blocker-data {
        status: new-status,
        updated-at: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; title: blocker-to-experiment-mapper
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


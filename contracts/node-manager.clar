;; title: node-manager
;; version: 1.0.0
;; summary: Core contract managing node operations, state, and access control
;; description: Manages Layer 2 node registration, lifecycle, state updates, and permissions

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-state (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-node-inactive (err u105))
(define-constant err-invalid-endpoint (err u106))
(define-constant err-insufficient-stake (err u107))
(define-constant err-cooldown-period (err u108))
(define-constant err-max-nodes-reached (err u109))

;; Node state constants
(define-constant state-inactive u0)
(define-constant state-active u1)
(define-constant state-paused u2)
(define-constant state-slashed u3)
(define-constant state-decommissioned u4)

;; Configuration constants
(define-constant minimum-stake u1000000)
(define-constant cooldown-blocks u144) ;; ~24 hours
(define-constant max-nodes-per-operator u10)

;; data vars
(define-data-var node-nonce uint u0)
(define-data-var total-active-nodes uint u0)
(define-data-var minimum-required-stake uint minimum-stake)
(define-data-var slash-percentage uint u10) ;; 10%

;; data maps
(define-map nodes
  { node-id: uint }
  {
    operator: principal,
    endpoint: (string-ascii 256),
    stake: uint,
    state: uint,
    registered-at: uint,
    last-update: uint,
    uptime-score: uint,
    total-requests: uint,
    failed-requests: uint
  }
)

(define-map node-operators
  { operator: principal }
  {
    total-nodes: uint,
    active-nodes: uint,
    total-stake: uint,
    reputation: uint,
    registered-at: uint
  }
)

(define-map operator-nodes
  { operator: principal, index: uint }
  { node-id: uint }
)

(define-map node-permissions
  { node-id: uint, address: principal }
  { can-update: bool, can-pause: bool }
)

(define-map authorized-admins
  { admin: principal }
  { authorized: bool }
)

(define-map node-metadata
  { node-id: uint }
  {
    version: (string-ascii 32),
    region: (string-ascii 64),
    description: (string-ascii 256)
  }
)

(define-map decommission-requests
  { node-id: uint }
  { requested-at: uint, cooldown-end: uint }
)

;; private functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-authorized-admin (address principal))
  (or (is-contract-owner)
      (default-to false (get authorized (map-get? authorized-admins { admin: address }))))
)

(define-private (calculate-uptime-score (total uint) (failed uint))
  (if (is-eq total u0)
    u100
    (let ((success-rate (/ (* (- total failed) u100) total)))
      success-rate
    )
  )
)

(define-private (is-valid-state-transition (current-state uint) (new-state uint))
  (or 
    (and (is-eq current-state state-inactive) (is-eq new-state state-active))
    (and (is-eq current-state state-active) (is-eq new-state state-paused))
    (and (is-eq current-state state-active) (is-eq new-state state-slashed))
    (and (is-eq current-state state-paused) (is-eq new-state state-active))
    (and (is-eq current-state state-paused) (is-eq new-state state-decommissioned))
    (and (is-eq current-state state-active) (is-eq new-state state-decommissioned))
  )
)

(define-private (update-operator-stats (operator principal) (node-count-delta int) (active-delta int) (stake-delta int))
  (let
    (
      (operator-data (default-to 
        { total-nodes: u0, active-nodes: u0, total-stake: u0, reputation: u0, registered-at: stacks-block-height }
        (map-get? node-operators { operator: operator })
      ))
    )
    (map-set node-operators
      { operator: operator }
      {
        total-nodes: (if (< node-count-delta 0) 
                       (- (get total-nodes operator-data) (to-uint (- 0 node-count-delta)))
                       (+ (get total-nodes operator-data) (to-uint node-count-delta))),
        active-nodes: (if (< active-delta 0)
                        (- (get active-nodes operator-data) (to-uint (- 0 active-delta)))
                        (+ (get active-nodes operator-data) (to-uint active-delta))),
        total-stake: (if (< stake-delta 0)
                       (- (get total-stake operator-data) (to-uint (- 0 stake-delta)))
                       (+ (get total-stake operator-data) (to-uint stake-delta))),
        reputation: (get reputation operator-data),
        registered-at: (get registered-at operator-data)
      }
    )
  )
)

;; public functions
(define-public (register-node (endpoint (string-ascii 256)) (stake uint) (version (string-ascii 32)) (region (string-ascii 64)))
  (let
    (
      (node-id (var-get node-nonce))
      (operator-info (default-to { total-nodes: u0, active-nodes: u0, total-stake: u0, reputation: u0, registered-at: stacks-block-height }
                                   (map-get? node-operators { operator: tx-sender })))
    )
    (asserts! (>= stake (var-get minimum-required-stake)) err-insufficient-stake)
    (asserts! (< (get total-nodes operator-info) max-nodes-per-operator) err-max-nodes-reached)
    (map-set nodes
      { node-id: node-id }
      {
        operator: tx-sender,
        endpoint: endpoint,
        stake: stake,
        state: state-inactive,
        registered-at: stacks-block-height,
        last-update: stacks-block-height,
        uptime-score: u100,
        total-requests: u0,
        failed-requests: u0
      }
    )
    (map-set node-metadata
      { node-id: node-id }
      { version: version, region: region, description: "" }
    )
    (map-set operator-nodes
      { operator: tx-sender, index: (get total-nodes operator-info) }
      { node-id: node-id }
    )
    (update-operator-stats tx-sender 1 0 (to-int stake))
    (var-set node-nonce (+ node-id u1))
    (ok node-id)
  )
)

(define-public (activate-node (node-id uint))
  (let
    (
      (node (unwrap! (map-get? nodes { node-id: node-id }) err-not-found))
    )
    (asserts! (is-eq (get operator node) tx-sender) err-unauthorized)
    (asserts! (is-eq (get state node) state-inactive) err-invalid-state)
    (asserts! (is-valid-state-transition (get state node) state-active) err-invalid-state)
    (map-set nodes
      { node-id: node-id }
      (merge node { state: state-active, last-update: stacks-block-height })
    )
    (update-operator-stats tx-sender 0 1 0)
    (var-set total-active-nodes (+ (var-get total-active-nodes) u1))
    (ok true)
  )
)

(define-public (pause-node (node-id uint))
  (let
    (
      (node (unwrap! (map-get? nodes { node-id: node-id }) err-not-found))
      (permissions (map-get? node-permissions { node-id: node-id, address: tx-sender }))
    )
    (asserts! (or (is-eq (get operator node) tx-sender)
                  (and (is-some permissions) (get can-pause (unwrap-panic permissions))))
              err-unauthorized)
    (asserts! (is-eq (get state node) state-active) err-invalid-state)
    (map-set nodes
      { node-id: node-id }
      (merge node { state: state-paused, last-update: stacks-block-height })
    )
    (update-operator-stats (get operator node) 0 -1 0)
    (var-set total-active-nodes (- (var-get total-active-nodes) u1))
    (ok true)
  )
)

(define-public (resume-node (node-id uint))
  (let
    (
      (node (unwrap! (map-get? nodes { node-id: node-id }) err-not-found))
    )
    (asserts! (is-eq (get operator node) tx-sender) err-unauthorized)
    (asserts! (is-eq (get state node) state-paused) err-invalid-state)
    (map-set nodes
      { node-id: node-id }
      (merge node { state: state-active, last-update: stacks-block-height })
    )
    (update-operator-stats tx-sender 0 1 0)
    (var-set total-active-nodes (+ (var-get total-active-nodes) u1))
    (ok true)
  )
)

(define-public (update-node-endpoint (node-id uint) (new-endpoint (string-ascii 256)))
  (let
    (
      (node (unwrap! (map-get? nodes { node-id: node-id }) err-not-found))
      (permissions (map-get? node-permissions { node-id: node-id, address: tx-sender }))
    )
    (asserts! (or (is-eq (get operator node) tx-sender)
                  (and (is-some permissions) (get can-update (unwrap-panic permissions))))
              err-unauthorized)
    (map-set nodes
      { node-id: node-id }
      (merge node { endpoint: new-endpoint, last-update: stacks-block-height })
    )
    (ok true)
  )
)

(define-public (record-request (node-id uint) (success bool))
  (let
    (
      (node (unwrap! (map-get? nodes { node-id: node-id }) err-not-found))
      (new-total (+ (get total-requests node) u1))
      (new-failed (if success (get failed-requests node) (+ (get failed-requests node) u1)))
      (new-uptime (calculate-uptime-score new-total new-failed))
    )
    (asserts! (is-authorized-admin tx-sender) err-unauthorized)
    (asserts! (is-eq (get state node) state-active) err-node-inactive)
    (map-set nodes
      { node-id: node-id }
      (merge node {
        total-requests: new-total,
        failed-requests: new-failed,
        uptime-score: new-uptime,
        last-update: stacks-block-height
      })
    )
    (ok new-uptime)
  )
)

(define-public (slash-node (node-id uint))
  (let
    (
      (node (unwrap! (map-get? nodes { node-id: node-id }) err-not-found))
      (slash-amount (/ (* (get stake node) (var-get slash-percentage)) u100))
      (new-stake (- (get stake node) slash-amount))
    )
    (asserts! (is-authorized-admin tx-sender) err-unauthorized)
    (asserts! (is-eq (get state node) state-active) err-invalid-state)
    (map-set nodes
      { node-id: node-id }
      (merge node { state: state-slashed, stake: new-stake, last-update: stacks-block-height })
    )
    (update-operator-stats (get operator node) 0 -1 (- 0 (to-int slash-amount)))
    (var-set total-active-nodes (- (var-get total-active-nodes) u1))
    (ok slash-amount)
  )
)

(define-public (request-decommission (node-id uint))
  (let
    (
      (node (unwrap! (map-get? nodes { node-id: node-id }) err-not-found))
      (cooldown-end (+ stacks-block-height cooldown-blocks))
    )
    (asserts! (is-eq (get operator node) tx-sender) err-unauthorized)
    (asserts! (or (is-eq (get state node) state-active) (is-eq (get state node) state-paused)) err-invalid-state)
    (map-set decommission-requests
      { node-id: node-id }
      { requested-at: stacks-block-height, cooldown-end: cooldown-end }
    )
    (ok cooldown-end)
  )
)

(define-public (complete-decommission (node-id uint))
  (let
    (
      (node (unwrap! (map-get? nodes { node-id: node-id }) err-not-found))
      (decommission-req (unwrap! (map-get? decommission-requests { node-id: node-id }) err-not-found))
    )
    (asserts! (is-eq (get operator node) tx-sender) err-unauthorized)
    (asserts! (>= stacks-block-height (get cooldown-end decommission-req)) err-cooldown-period)
    (map-set nodes
      { node-id: node-id }
      (merge node { state: state-decommissioned, last-update: stacks-block-height })
    )
    (if (is-eq (get state node) state-active)
      (begin
        (update-operator-stats (get operator node) -1 -1 (- 0 (to-int (get stake node))))
        (var-set total-active-nodes (- (var-get total-active-nodes) u1))
      )
      (update-operator-stats (get operator node) -1 0 (- 0 (to-int (get stake node))))
    )
    (map-delete decommission-requests { node-id: node-id })
    (ok true)
  )
)

(define-public (grant-permission (node-id uint) (address principal) (can-update bool) (can-pause bool))
  (let
    (
      (node (unwrap! (map-get? nodes { node-id: node-id }) err-not-found))
    )
    (asserts! (is-eq (get operator node) tx-sender) err-unauthorized)
    (map-set node-permissions
      { node-id: node-id, address: address }
      { can-update: can-update, can-pause: can-pause }
    )
    (ok true)
  )
)

(define-public (authorize-admin (admin principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (map-set authorized-admins
      { admin: admin }
      { authorized: true }
    )
    (ok true)
  )
)

(define-public (revoke-admin (admin principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (map-set authorized-admins
      { admin: admin }
      { authorized: false }
    )
    (ok true)
  )
)

(define-public (update-minimum-stake (new-minimum uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (var-set minimum-required-stake new-minimum)
    (ok true)
  )
)

;; read only functions
(define-read-only (get-node (node-id uint))
  (ok (map-get? nodes { node-id: node-id }))
)

(define-read-only (get-node-metadata (node-id uint))
  (ok (map-get? node-metadata { node-id: node-id }))
)

(define-read-only (get-operator-info (operator principal))
  (ok (map-get? node-operators { operator: operator }))
)

(define-read-only (get-operator-node (operator principal) (index uint))
  (ok (map-get? operator-nodes { operator: operator, index: index }))
)

(define-read-only (get-node-permissions (node-id uint) (address principal))
  (ok (map-get? node-permissions { node-id: node-id, address: address }))
)

(define-read-only (get-total-active-nodes)
  (ok (var-get total-active-nodes))
)

(define-read-only (get-node-nonce)
  (ok (var-get node-nonce))
)

(define-read-only (is-admin (address principal))
  (ok (is-authorized-admin address))
)

(define-read-only (get-decommission-request (node-id uint))
  (ok (map-get? decommission-requests { node-id: node-id }))
)


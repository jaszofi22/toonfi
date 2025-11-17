;; ToonFi - Animation Distribution Hub with NFT Royalties
;; This contract manages animation NFTs, royalty distribution, licensing, and streaming revenue

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-percentage (err u104))
(define-constant err-insufficient-payment (err u105))
(define-constant err-invalid-license (err u106))
(define-constant err-transfer-failed (err u107))
(define-constant err-invalid-amount (err u108))
(define-constant err-not-creator (err u109))
(define-constant err-license-expired (err u110))

;; Maximum royalty percentage (20%)
(define-constant max-royalty-percentage u2000)
(define-constant percentage-base u10000)

;; License types
(define-constant license-personal u1)
(define-constant license-commercial u2)
(define-constant license-derivative u3)
(define-constant license-distribution u4)

;; Data Variables
(define-data-var animation-id-nonce uint u0)
(define-data-var license-id-nonce uint u0)
(define-data-var platform-fee-percentage uint u500) ;; 5%
(define-data-var total-animations-minted uint u0)
(define-data-var total-royalties-paid uint u0)
(define-data-var total-streaming-revenue uint u0)

;; Data Maps

;; Animation NFT metadata
(define-map animations
  uint
  {
    creator: principal,
    owner: principal,
    title: (string-ascii 100),
    content-uri: (string-ascii 256),
    royalty-percentage: uint,
    mint-block: uint,
    total-views: uint,
    total-revenue: uint,
    is-active: bool
  }
)

;; Creator profile and statistics
(define-map creator-stats
  principal
  {
    total-animations: uint,
    total-earned: uint,
    total-views: uint,
    registered-block: uint
  }
)

;; License ownership records
(define-map licenses
  uint
  {
    animation-id: uint,
    licensee: principal,
    license-type: uint,
    purchase-price: uint,
    purchase-block: uint,
    expiry-block: uint,
    is-active: bool
  }
)

;; Streaming partner registrations
(define-map streaming-partners
  principal
  {
    partner-name: (string-ascii 50),
    registered-block: uint,
    total-paid: uint,
    is-approved: bool
  }
)

;; Per-animation streaming statistics
(define-map animation-streaming-stats
  uint
  {
    total-streams: uint,
    total-stream-revenue: uint,
    last-stream-block: uint
  }
)

;; Secondary sale tracking
(define-map secondary-sales
  { animation-id: uint, sale-id: uint }
  {
    seller: principal,
    buyer: principal,
    sale-price: uint,
    royalty-paid: uint,
    sale-block: uint
  }
)

(define-map animation-sale-count uint uint)

;; Royalty withdrawal balances
(define-map creator-balances principal uint)

;; License prices per type per animation
(define-map animation-license-prices
  { animation-id: uint, license-type: uint }
  uint
)

;; User license ownership tracking
(define-map user-licenses
  { user: principal, animation-id: uint, license-type: uint }
  bool
)

;; Read-only functions

(define-read-only (get-animation (animation-id uint))
  (map-get? animations animation-id)
)

(define-read-only (get-creator-stats (creator principal))
  (map-get? creator-stats creator)
)

(define-read-only (get-license (license-id uint))
  (map-get? licenses license-id)
)

(define-read-only (get-streaming-partner (partner principal))
  (map-get? streaming-partners partner)
)

(define-read-only (get-animation-streaming-stats (animation-id uint))
  (map-get? animation-streaming-stats animation-id)
)

(define-read-only (get-creator-balance (creator principal))
  (default-to u0 (map-get? creator-balances creator))
)

(define-read-only (get-platform-fee-percentage)
  (ok (var-get platform-fee-percentage))
)

(define-read-only (get-total-animations)
  (ok (var-get total-animations-minted))
)

(define-read-only (get-total-royalties-paid)
  (ok (var-get total-royalties-paid))
)

(define-read-only (get-animation-license-price (animation-id uint) (license-type uint))
  (map-get? animation-license-prices { animation-id: animation-id, license-type: license-type })
)

(define-read-only (has-license (user principal) (animation-id uint) (license-type uint))
  (default-to false (map-get? user-licenses { user: user, animation-id: animation-id, license-type: license-type }))
)

(define-read-only (get-secondary-sale (animation-id uint) (sale-id uint))
  (map-get? secondary-sales { animation-id: animation-id, sale-id: sale-id })
)

;; Private functions

(define-private (calculate-royalty (sale-price uint) (royalty-percentage uint))
  (/ (* sale-price royalty-percentage) percentage-base)
)

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-percentage)) percentage-base)
)

;; Public functions

;; Mint new animation NFT
(define-public (mint-animation (title (string-ascii 100)) (content-uri (string-ascii 256)) (royalty-percentage uint))
  (let
    (
      (new-id (+ (var-get animation-id-nonce) u1))
      (creator tx-sender)
    )
    (asserts! (<= royalty-percentage max-royalty-percentage) err-invalid-percentage)
    
    (map-set animations new-id {
      creator: creator,
      owner: creator,
      title: title,
      content-uri: content-uri,
      royalty-percentage: royalty-percentage,
      mint-block: stacks-block-height,
      total-views: u0,
      total-revenue: u0,
      is-active: true
    })
    
    (map-set animation-streaming-stats new-id {
      total-streams: u0,
      total-stream-revenue: u0,
      last-stream-block: u0
    })
    
    (map-set animation-sale-count new-id u0)
    
    (match (map-get? creator-stats creator)
      existing-stats
        (map-set creator-stats creator {
          total-animations: (+ (get total-animations existing-stats) u1),
          total-earned: (get total-earned existing-stats),
          total-views: (get total-views existing-stats),
          registered-block: (get registered-block existing-stats)
        })
      (map-set creator-stats creator {
        total-animations: u1,
        total-earned: u0,
        total-views: u0,
        registered-block: stacks-block-height
      })
    )
    
    (var-set animation-id-nonce new-id)
    (var-set total-animations-minted (+ (var-get total-animations-minted) u1))
    (ok new-id)
  )
)

;; Transfer animation ownership with royalty payment
(define-public (transfer-animation (animation-id uint) (new-owner principal) (sale-price uint))
  (let
    (
      (animation (unwrap! (map-get? animations animation-id) err-not-found))
      (current-owner (get owner animation))
      (creator (get creator animation))
      (royalty-percentage (get royalty-percentage animation))
      (royalty-amount (calculate-royalty sale-price royalty-percentage))
      (platform-fee (calculate-platform-fee sale-price))
      (seller-proceeds (- (- sale-price royalty-amount) platform-fee))
      (sale-count (default-to u0 (map-get? animation-sale-count animation-id)))
    )
    (asserts! (is-eq tx-sender current-owner) err-unauthorized)
    (asserts! (> sale-price u0) err-invalid-amount)
    
    ;; Transfer payment from buyer
    (try! (stx-transfer? sale-price tx-sender current-owner))
    
    ;; Pay royalty to creator if not the seller
    (if (not (is-eq creator current-owner))
      (begin
        (try! (stx-transfer? royalty-amount current-owner creator))
        (map-set creator-balances creator 
          (+ (default-to u0 (map-get? creator-balances creator)) royalty-amount)
        )
        (var-set total-royalties-paid (+ (var-get total-royalties-paid) royalty-amount))
      )
      true
    )
    
    ;; Pay platform fee
    (try! (stx-transfer? platform-fee current-owner contract-owner))
    
    ;; Update ownership
    (map-set animations animation-id (merge animation { owner: new-owner }))
    
    ;; Record secondary sale
    (map-set secondary-sales 
      { animation-id: animation-id, sale-id: (+ sale-count u1) }
      {
        seller: current-owner,
        buyer: new-owner,
        sale-price: sale-price,
        royalty-paid: royalty-amount,
        sale-block: stacks-block-height
      }
    )
    
    (map-set animation-sale-count animation-id (+ sale-count u1))
    
    (ok true)
  )
)

;; Set license price for an animation
(define-public (set-license-price (animation-id uint) (license-type uint) (price uint))
  (let
    (
      (animation (unwrap! (map-get? animations animation-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator animation)) err-not-creator)
    (asserts! (and (>= license-type license-personal) (<= license-type license-distribution)) err-invalid-license)
    
    (map-set animation-license-prices 
      { animation-id: animation-id, license-type: license-type }
      price
    )
    (ok true)
  )
)

;; Purchase a license for an animation
(define-public (purchase-license (animation-id uint) (license-type uint) (duration-blocks uint))
  (let
    (
      (animation (unwrap! (map-get? animations animation-id) err-not-found))
      (creator (get creator animation))
      (license-price (unwrap! (map-get? animation-license-prices 
        { animation-id: animation-id, license-type: license-type }) err-not-found))
      (new-license-id (+ (var-get license-id-nonce) u1))
      (platform-fee (calculate-platform-fee license-price))
      (creator-payment (- license-price platform-fee))
    )
    (asserts! (and (>= license-type license-personal) (<= license-type license-distribution)) err-invalid-license)
    (asserts! (> license-price u0) err-insufficient-payment)
    
    ;; Transfer payment
    (try! (stx-transfer? creator-payment tx-sender creator))
    (try! (stx-transfer? platform-fee tx-sender contract-owner))
    
    ;; Create license record
    (map-set licenses new-license-id {
      animation-id: animation-id,
      licensee: tx-sender,
      license-type: license-type,
      purchase-price: license-price,
      purchase-block: stacks-block-height,
      expiry-block: (+ stacks-block-height duration-blocks),
      is-active: true
    })
    
    ;; Track user license ownership
    (map-set user-licenses 
      { user: tx-sender, animation-id: animation-id, license-type: license-type }
      true
    )
    
    ;; Update creator stats
    (match (map-get? creator-stats creator)
      stats
        (map-set creator-stats creator (merge stats {
          total-earned: (+ (get total-earned stats) creator-payment)
        }))
      true
    )
    
    ;; Update animation revenue
    (map-set animations animation-id (merge animation {
      total-revenue: (+ (get total-revenue animation) license-price)
    }))
    
    (var-set license-id-nonce new-license-id)
    (ok new-license-id)
  )
)

;; Register as a streaming partner
(define-public (register-streaming-partner (partner-name (string-ascii 50)))
  (begin
    (asserts! (is-none (map-get? streaming-partners tx-sender)) err-already-exists)
    
    (map-set streaming-partners tx-sender {
      partner-name: partner-name,
      registered-block: stacks-block-height,
      total-paid: u0,
      is-approved: false
    })
    (ok true)
  )
)

;; Approve streaming partner (owner only)
(define-public (approve-streaming-partner (partner principal))
  (let
    (
      (partner-info (unwrap! (map-get? streaming-partners partner) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set streaming-partners partner (merge partner-info { is-approved: true }))
    (ok true)
  )
)

;; Record streaming view and distribute revenue
(define-public (record-stream-view (animation-id uint) (stream-payment uint))
  (let
    (
      (animation (unwrap! (map-get? animations animation-id) err-not-found))
      (creator (get creator animation))
      (partner-info (unwrap! (map-get? streaming-partners tx-sender) err-unauthorized))
      (streaming-stats (unwrap! (map-get? animation-streaming-stats animation-id) err-not-found))
      (platform-fee (calculate-platform-fee stream-payment))
      (creator-payment (- stream-payment platform-fee))
    )
    (asserts! (get is-approved partner-info) err-unauthorized)
    (asserts! (> stream-payment u0) err-invalid-amount)
    
    ;; Transfer payments
    (try! (stx-transfer? creator-payment tx-sender creator))
    (try! (stx-transfer? platform-fee tx-sender contract-owner))
    
    ;; Update animation stats
    (map-set animations animation-id (merge animation {
      total-views: (+ (get total-views animation) u1),
      total-revenue: (+ (get total-revenue animation) stream-payment)
    }))
    
    ;; Update streaming stats
    (map-set animation-streaming-stats animation-id {
      total-streams: (+ (get total-streams streaming-stats) u1),
      total-stream-revenue: (+ (get total-stream-revenue streaming-stats) stream-payment),
      last-stream-block: stacks-block-height
    })
    
    ;; Update partner stats
    (map-set streaming-partners tx-sender (merge partner-info {
      total-paid: (+ (get total-paid partner-info) stream-payment)
    }))
    
    ;; Update creator stats
    (match (map-get? creator-stats creator)
      stats
        (map-set creator-stats creator (merge stats {
          total-earned: (+ (get total-earned stats) creator-payment),
          total-views: (+ (get total-views stats) u1)
        }))
      true
    )
    
    (var-set total-streaming-revenue (+ (var-get total-streaming-revenue) stream-payment))
    (ok true)
  )
)

;; Update animation metadata (creator only)
(define-public (update-animation-metadata (animation-id uint) (new-title (string-ascii 100)) (new-uri (string-ascii 256)))
  (let
    (
      (animation (unwrap! (map-get? animations animation-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator animation)) err-not-creator)
    
    (map-set animations animation-id (merge animation {
      title: new-title,
      content-uri: new-uri
    }))
    (ok true)
  )
)

;; Deactivate animation (creator only)
(define-public (deactivate-animation (animation-id uint))
  (let
    (
      (animation (unwrap! (map-get? animations animation-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator animation)) err-not-creator)
    
    (map-set animations animation-id (merge animation { is-active: false }))
    (ok true)
  )
)

;; Reactivate animation (creator only)
(define-public (reactivate-animation (animation-id uint))
  (let
    (
      (animation (unwrap! (map-get? animations animation-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator animation)) err-not-creator)
    
    (map-set animations animation-id (merge animation { is-active: true }))
    (ok true)
  )
)

;; Update platform fee (owner only)
(define-public (update-platform-fee (new-fee-percentage uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-fee-percentage u1000) err-invalid-percentage) ;; Max 10%
    
    (var-set platform-fee-percentage new-fee-percentage)
    (ok true)
  )
)

;; Withdraw creator balance
(define-public (withdraw-creator-balance (amount uint))
  (let
    (
      (current-balance (default-to u0 (map-get? creator-balances tx-sender)))
    )
    (asserts! (>= current-balance amount) err-insufficient-payment)
    (asserts! (> amount u0) err-invalid-amount)
    
    (try! (stx-transfer? amount contract-owner tx-sender))
    (map-set creator-balances tx-sender (- current-balance amount))
    (ok true)
  )
)

;; title: animation-hub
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


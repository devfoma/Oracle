;; Oracle - Decentralized Prediction Market Smart Contract
;; A sophisticated prediction market platform on Stacks blockchain

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-market-not-found (err u101))
(define-constant err-market-closed (err u102))
(define-constant err-market-resolved (err u103))
(define-constant err-invalid-outcome (err u104))
(define-constant err-insufficient-funds (err u105))
(define-constant err-no-position (err u106))
(define-constant err-invalid-shares (err u107))
(define-constant err-market-not-resolved (err u108))
(define-constant err-already-claimed (err u109))
(define-constant err-invalid-resolution (err u110))
(define-constant err-market-expired (err u111))
(define-constant err-invalid-deadline (err u112))
(define-constant err-unauthorized (err u113))
(define-constant err-invalid-fee (err u114))
(define-constant err-paused (err u115))

;; Data Variables
(define-data-var market-nonce uint u0)
(define-data-var protocol-fee-percentage uint u200) ;; 2% = 200 basis points
(define-data-var min-market-duration uint u1440) ;; ~1 day in blocks
(define-data-var max-market-duration uint u525600) ;; ~1 year in blocks
(define-data-var emergency-pause bool false)
(define-data-var total-fees-collected uint u0)

;; Data Maps
(define-map markets
    uint
    {
        creator: principal,
        title: (string-ascii 256),
        description: (string-ascii 1024),
        resolution-source: (string-ascii 256),
        deadline: uint,
        resolved: bool,
        outcome: (optional uint),
        total-yes-shares: uint,
        total-no-shares: uint,
        liquidity-pool: uint,
        creation-block: uint,
        resolved-block: (optional uint),
        disputed: bool,
        category: (string-ascii 64)
    }
)

(define-map user-positions
    {market-id: uint, user: principal}
    {
        yes-shares: uint,
        no-shares: uint,
        claimed: bool,
        initial-stake: uint
    }
)

(define-map market-liquidity-providers
    {market-id: uint, provider: principal}
    {
        liquidity-provided: uint,
        fees-earned: uint,
        withdrawn: bool
    }
)

(define-map user-stats
    principal
    {
        markets-created: uint,
        markets-participated: uint,
        total-staked: uint,
        total-earned: uint,
        reputation-score: uint
    }
)

(define-map market-disputes
    uint
    {
        disputer: principal,
        reason: (string-ascii 256),
        dispute-block: uint,
        resolved: bool,
        resolution: (optional bool)
    }
)

;; Private Functions
(define-private (calculate-shares (amount uint) (total-shares uint) (total-opposite uint))
    (if (is-eq total-shares u0)
        amount
        (/ (* amount total-opposite) total-shares)
    )
)

(define-private (calculate-payout (shares uint) (total-winning-shares uint) (pool uint))
    (if (is-eq total-winning-shares u0)
        u0
        (/ (* shares pool) total-winning-shares)
    )
)

(define-private (apply-fee (amount uint))
    (let ((fee (/ (* amount (var-get protocol-fee-percentage)) u10000)))
        {
            amount-after-fee: (- amount fee),
            fee: fee
        }
    )
)

(define-private (update-user-stats (user principal) (amount uint) (is-creator bool))
    (let ((stats (default-to 
            {markets-created: u0, markets-participated: u0, total-staked: u0, total-earned: u0, reputation-score: u100}
            (map-get? user-stats user))))
        (map-set user-stats user
            (merge stats {
                markets-created: (if is-creator (+ (get markets-created stats) u1) (get markets-created stats)),
                markets-participated: (if is-creator (get markets-participated stats) (+ (get markets-participated stats) u1)),
                total-staked: (+ (get total-staked stats) amount)
            })
        )
    )
)

;; Public Functions

;; Create a new prediction market
(define-public (create-market (title (string-ascii 256)) 
                             (description (string-ascii 1024))
                             (resolution-source (string-ascii 256))
                             (deadline uint)
                             (category (string-ascii 64))
                             (initial-liquidity uint))
    (let ((market-id (+ (var-get market-nonce) u1))
          (current-block stacks-block-height))
        (asserts! (not (var-get emergency-pause)) err-paused)
        (asserts! (> initial-liquidity u0) err-insufficient-funds)
        (asserts! (> deadline current-block) err-invalid-deadline)
        (asserts! (and (>= (- deadline current-block) (var-get min-market-duration))
                      (<= (- deadline current-block) (var-get max-market-duration)))
                 err-invalid-deadline)
        
        ;; Transfer initial liquidity
        (try! (stx-transfer? initial-liquidity tx-sender (as-contract tx-sender)))
        
        ;; Create market
        (map-set markets market-id {
            creator: tx-sender,
            title: title,
            description: description,
            resolution-source: resolution-source,
            deadline: deadline,
            resolved: false,
            outcome: none,
            total-yes-shares: u0,
            total-no-shares: u0,
            liquidity-pool: initial-liquidity,
            creation-block: current-block,
            resolved-block: none,
            disputed: false,
            category: category
        })
        
        ;; Record liquidity provider
        (map-set market-liquidity-providers 
            {market-id: market-id, provider: tx-sender}
            {liquidity-provided: initial-liquidity, fees-earned: u0, withdrawn: false}
        )
        
        ;; Update stats
        (update-user-stats tx-sender initial-liquidity true)
        
        ;; Update nonce
        (var-set market-nonce market-id)
        (ok market-id)
    )
)

;; Buy shares in a market
(define-public (buy-shares (market-id uint) (outcome bool) (amount uint))
    (let ((market (unwrap! (map-get? markets market-id) err-market-not-found))
          (current-position (default-to 
                {yes-shares: u0, no-shares: u0, claimed: false, initial-stake: u0}
                (map-get? user-positions {market-id: market-id, user: tx-sender})))
          (shares-to-mint (if outcome
                            (calculate-shares amount (get total-yes-shares market) (get total-no-shares market))
                            (calculate-shares amount (get total-no-shares market) (get total-yes-shares market)))))
        
        (asserts! (not (var-get emergency-pause)) err-paused)
        (asserts! (not (get resolved market)) err-market-resolved)
        (asserts! (< stacks-block-height (get deadline market)) err-market-closed)
        (asserts! (> amount u0) err-invalid-shares)
        (asserts! (> shares-to-mint u0) err-invalid-shares)
        
        ;; Transfer STX
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        
        ;; Update market
        (map-set markets market-id
            (merge market {
                total-yes-shares: (if outcome 
                                    (+ (get total-yes-shares market) shares-to-mint)
                                    (get total-yes-shares market)),
                total-no-shares: (if outcome
                                   (get total-no-shares market)
                                   (+ (get total-no-shares market) shares-to-mint)),
                liquidity-pool: (+ (get liquidity-pool market) amount)
            })
        )
        
        ;; Update position
        (map-set user-positions 
            {market-id: market-id, user: tx-sender}
            (merge current-position {
                yes-shares: (if outcome 
                              (+ (get yes-shares current-position) shares-to-mint)
                              (get yes-shares current-position)),
                no-shares: (if outcome
                             (get no-shares current-position)
                             (+ (get no-shares current-position) shares-to-mint)),
                initial-stake: (+ (get initial-stake current-position) amount)
            })
        )
        
        ;; Update stats
        (update-user-stats tx-sender amount false)
        
        (ok shares-to-mint)
    )
)

;; Sell shares
(define-public (sell-shares (market-id uint) (outcome bool) (shares uint))
    (let ((market (unwrap! (map-get? markets market-id) err-market-not-found))
          (position (unwrap! (map-get? user-positions {market-id: market-id, user: tx-sender}) err-no-position))
          (shares-owned (if outcome (get yes-shares position) (get no-shares position)))
          (total-shares (if outcome (get total-yes-shares market) (get total-no-shares market)))
          (total-opposite (if outcome (get total-no-shares market) (get total-yes-shares market)))
          (payout-amount (calculate-shares shares total-opposite total-shares))
          (fee-result (apply-fee payout-amount)))
        
        (asserts! (not (var-get emergency-pause)) err-paused)
        (asserts! (not (get resolved market)) err-market-resolved)
        (asserts! (< stacks-block-height (get deadline market)) err-market-closed)
        (asserts! (>= shares-owned shares) err-insufficient-funds)
        (asserts! (> shares u0) err-invalid-shares)
        
        ;; Update market
        (map-set markets market-id
            (merge market {
                total-yes-shares: (if outcome 
                                    (- (get total-yes-shares market) shares)
                                    (get total-yes-shares market)),
                total-no-shares: (if outcome
                                   (get total-no-shares market)
                                   (- (get total-no-shares market) shares)),
                liquidity-pool: (- (get liquidity-pool market) (get amount-after-fee fee-result))
            })
        )
        
        ;; Update position
        (map-set user-positions 
            {market-id: market-id, user: tx-sender}
            (merge position {
                yes-shares: (if outcome 
                              (- (get yes-shares position) shares)
                              (get yes-shares position)),
                no-shares: (if outcome
                             (get no-shares position)
                             (- (get no-shares position) shares))
            })
        )
        
        ;; Update fees collected
        (var-set total-fees-collected (+ (var-get total-fees-collected) (get fee fee-result)))
        
        ;; Transfer payout
        (try! (as-contract (stx-transfer? (get amount-after-fee fee-result) tx-sender tx-sender)))
        
        (ok (get amount-after-fee fee-result))
    )
)

;; Resolve market
(define-public (resolve-market (market-id uint) (outcome uint))
    (let ((market (unwrap! (map-get? markets market-id) err-market-not-found)))
        (asserts! (not (var-get emergency-pause)) err-paused)
        (asserts! (or (is-eq tx-sender (get creator market)) 
                     (is-eq tx-sender contract-owner)) err-unauthorized)
        (asserts! (not (get resolved market)) err-market-resolved)
        (asserts! (>= stacks-block-height (get deadline market)) err-market-expired)
        (asserts! (or (is-eq outcome u0) (is-eq outcome u1)) err-invalid-resolution)
        
        ;; Update market
        (map-set markets market-id
            (merge market {
                resolved: true,
                outcome: (some outcome),
                resolved-block: (some stacks-block-height)
            })
        )
        
        (ok true)
    )
)

;; Claim winnings
(define-public (claim-winnings (market-id uint))
    (let ((market (unwrap! (map-get? markets market-id) err-market-not-found))
          (position (unwrap! (map-get? user-positions {market-id: market-id, user: tx-sender}) err-no-position))
          (outcome (unwrap! (get outcome market) err-market-not-resolved))
          (winning-shares (if (is-eq outcome u1) 
                            (get yes-shares position)
                            (get no-shares position)))
          (total-winning-shares (if (is-eq outcome u1)
                                  (get total-yes-shares market)
                                  (get total-no-shares market)))
          (payout (calculate-payout winning-shares total-winning-shares (get liquidity-pool market))))
        
        (asserts! (not (var-get emergency-pause)) err-paused)
        (asserts! (get resolved market) err-market-not-resolved)
        (asserts! (not (get claimed position)) err-already-claimed)
        (asserts! (> winning-shares u0) err-no-position)
        
        ;; Mark as claimed
        (map-set user-positions 
            {market-id: market-id, user: tx-sender}
            (merge position {claimed: true})
        )
        
        ;; Update user stats
        (let ((stats (unwrap! (map-get? user-stats tx-sender) err-unauthorized)))
            (map-set user-stats tx-sender
                (merge stats {total-earned: (+ (get total-earned stats) payout)})
            )
        )
        
        ;; Transfer winnings
        (try! (as-contract (stx-transfer? payout tx-sender tx-sender)))
        
        (ok payout)
    )
)

;; Dispute resolution
(define-public (dispute-market (market-id uint) (reason (string-ascii 256)))
    (let ((market (unwrap! (map-get? markets market-id) err-market-not-found)))
        (asserts! (get resolved market) err-market-not-resolved)
        (asserts! (not (get disputed market)) err-unauthorized)
        
        (map-set markets market-id
            (merge market {disputed: true})
        )
        
        (map-set market-disputes market-id {
            disputer: tx-sender,
            reason: reason,
            dispute-block: stacks-block-height,
            resolved: false,
            resolution: none
        })
        
        (ok true)
    )
)

;; Admin functions
(define-public (set-protocol-fee (new-fee uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= new-fee u1000) err-invalid-fee) ;; Max 10%
        (var-set protocol-fee-percentage new-fee)
        (ok true)
    )
)

(define-public (toggle-emergency-pause (pause bool))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set emergency-pause pause)
        (ok true)
    )
)

(define-public (withdraw-fees)
    (let ((fees (var-get total-fees-collected)))
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (> fees u0) err-insufficient-funds)
        (var-set total-fees-collected u0)
        (try! (as-contract (stx-transfer? fees tx-sender contract-owner)))
        (ok fees)
    )
)

;; Read-only functions
(define-read-only (get-market (market-id uint))
    (map-get? markets market-id)
)

(define-read-only (get-user-position (market-id uint) (user principal))
    (map-get? user-positions {market-id: market-id, user: user})
)

(define-read-only (get-user-stats (user principal))
    (map-get? user-stats user)
)

(define-read-only (get-market-odds (market-id uint))
    (let ((market (unwrap! (map-get? markets market-id) {yes: u0, no: u0})))
        (let ((total (+ (get total-yes-shares market) (get total-no-shares market))))
            (if (is-eq total u0)
                {yes: u5000, no: u5000} ;; 50-50 if no shares
                {
                    yes: (/ (* (get total-yes-shares market) u10000) total),
                    no: (/ (* (get total-no-shares market) u10000) total)
                }
            )
        )
    )
)

(define-read-only (calculate-buy-price (market-id uint) (outcome bool) (shares uint))
    (let ((market (unwrap! (map-get? markets market-id) u0)))
        (if outcome
            (calculate-shares shares (get total-no-shares market) (get total-yes-shares market))
            (calculate-shares shares (get total-yes-shares market) (get total-no-shares market))
        )
    )
)

(define-read-only (calculate-sell-price (market-id uint) (outcome bool) (shares uint))
    (let ((market (unwrap! (map-get? markets market-id) u0)))
        (let ((payout (if outcome
                        (calculate-shares shares (get total-no-shares market) (get total-yes-shares market))
                        (calculate-shares shares (get total-yes-shares market) (get total-no-shares market))))
              (fee-result (apply-fee payout)))
            (get amount-after-fee fee-result)
        )
    )
)

(define-read-only (get-protocol-info)
    {
        fee-percentage: (var-get protocol-fee-percentage),
        total-fees: (var-get total-fees-collected),
        paused: (var-get emergency-pause),
        total-markets: (var-get market-nonce),
        min-duration: (var-get min-market-duration),
        max-duration: (var-get max-market-duration)
    }
)
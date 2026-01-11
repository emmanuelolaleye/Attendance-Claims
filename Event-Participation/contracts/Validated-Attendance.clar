;; Event Attendance Verification and Rewards Protocol Contract
;;
;; This smart contract manages a decentralized system for tracking event attendance
;; and distributing cryptocurrency rewards to participants. Event creators establish
;; time-bound events with configurable reward structures. Participants register their
;; attendance through check-in/check-out mechanisms. Authorized validators confirm
;; legitimate participation. The contract automatically calculates and distributes
;; tiered rewards based on attendance duration once events conclude.

;; Access control error codes
(define-constant ERR-UNAUTHORIZED-ACCESS (err u100))
(define-constant ERR-INVALID-PRINCIPAL-ADDRESS (err u1002))
(define-constant ERR-VERIFIER-ALREADY-AUTHORIZED (err u1003))
(define-constant ERR-VERIFIER-NOT-AUTHORIZED (err u1004))

;; Reward distribution error codes
(define-constant ERR-REWARD-ALREADY-CLAIMED (err u101))
(define-constant ERR-NO-REWARD-AVAILABLE (err u104))
(define-constant ERR-INSUFFICIENT-TREASURY-BALANCE (err u106))

;; Event lifecycle error codes
(define-constant ERR-EVENT-NOT-FINISHED (err u102))
(define-constant ERR-EVENT-EXPIRED (err u103))
(define-constant ERR-EVENT-NOT-FOUND (err u105))
(define-constant ERR-DUPLICATE-EVENT-REGISTRATION (err u108))
(define-constant ERR-EVENT-CURRENTLY-INACTIVE (err u120))
(define-constant ERR-EVENT-ALREADY-DEACTIVATED (err u1006))

;; Event validation error codes
(define-constant ERR-INVALID-DURATION-RANGE (err u107))
(define-constant ERR-INVALID-START-TIME (err u110))
(define-constant ERR-INVALID-REWARD-CONFIGURATION (err u111))
(define-constant ERR-INVALID-MINIMUM-PARTICIPATION (err u112))
(define-constant ERR-INVALID-EVENT-TITLE (err u2000))
(define-constant ERR-INVALID-EVENT-DESCRIPTION (err u2001))
(define-constant ERR-INVALID-TEXT-FORMAT (err u2002))

;; Attendance verification error codes
(define-constant ERR-MISSING-CHECK-IN-RECORD (err u121))
(define-constant ERR-ATTENDANCE-ALREADY-VERIFIED (err u122))
(define-constant ERR-INVALID-PARTICIPANT-ADDRESS (err u123))

;; Treasury operation error codes
(define-constant ERR-INVALID-DEPOSIT-AMOUNT (err u1005))
(define-constant ERR-TRANSFER-OPERATION-FAILED (err u1007))

;; Event duration limits in blockchain blocks (approximately 10 minutes per block)
(define-constant max-event-duration-blocks u52560) ;; ~365 days
(define-constant min-event-duration-blocks u144)   ;; ~1 day

;; Maximum reward cap per participant to prevent excessive distributions
(define-constant max-reward-per-participant u1000000000000)

;; Text length constraints for event metadata
(define-constant min-title-length u3)
(define-constant max-title-length u50)
(define-constant min-description-length u10)
(define-constant max-description-length u200)

;; Standard burn address for validation checks
(define-constant burn-address 'SP000000000000000000002Q6VF78)

;; Contract owner with administrative privileges
(define-data-var contract-owner principal tx-sender)

;; Counter for generating unique event identifiers
(define-data-var event-id-counter uint u0)

;; Total funds available for reward distribution
(define-data-var treasury-balance uint u0)

;; Storage for event configuration and metadata
(define-map events
    uint 
    {
        title: (string-ascii 50),
        description: (string-ascii 200),
        start-block: uint,
        end-block: uint,
        base-reward: uint,
        bonus-reward: uint,
        min-attendance-blocks: uint,
        organizer: principal,
        active: bool
    })

;; Storage for participant attendance records
(define-map attendance-records
    { event-id: uint, participant: principal }
    {
        check-in-block: uint,
        check-out-block: uint,
        attendance-duration: uint,
        verified: bool
    })

;; Audit trail for verification actions
(define-map verification-logs
    { event-id: uint, participant: principal }
    {
        verifier: principal,
        verified-at-block: uint
    })

;; Record of reward claims to prevent duplicates
(define-map reward-claims
    { event-id: uint, participant: principal }
    {
        amount-claimed: uint,
        claimed-at-block: uint,
        reward-tier: uint ;; 1 = base only, 2 = base + bonus
    })

;; Registry of principals authorized to verify attendance
(define-map authorized-verifiers principal bool)

;; Returns the current contract owner
(define-read-only (get-owner)
    (var-get contract-owner))

;; Retrieves event details by identifier
(define-read-only (get-event (event-id uint))
    (map-get? events event-id))

;; Retrieves attendance record for a participant at an event
(define-read-only (get-attendance (event-id uint) (participant principal))
    (map-get? attendance-records { event-id: event-id, participant: participant }))

;; Retrieves reward claim record for a participant
(define-read-only (get-claim (event-id uint) (participant principal))
    (map-get? reward-claims { event-id: event-id, participant: participant }))

;; Checks if a principal is an authorized verifier
(define-read-only (is-verifier (verifier principal))
    (default-to false (map-get? authorized-verifiers verifier)))

;; Checks if an event exists
(define-read-only (event-exists (event-id uint))
    (is-some (map-get? events event-id)))

;; Determines if attendance can be verified
(define-read-only (can-verify-attendance (event-id uint) (participant principal))
    (let ((attendance (get-attendance event-id participant))
          (event (get-event event-id)))
        (and 
            (is-some attendance)
            (is-some event)
            (get active (unwrap! event false))
            (> (get check-in-block (unwrap! attendance false)) u0)
            (not (get verified (unwrap! attendance false)))
        )))

;; Retrieves verification audit information
(define-read-only (get-verification-log (event-id uint) (participant principal))
    (map-get? verification-logs { event-id: event-id, participant: participant }))

;; Returns comprehensive verification status with audit data
(define-read-only (get-verification-status (event-id uint) (participant principal))
    (let ((attendance (get-attendance event-id participant))
          (log (get-verification-log event-id participant)))
        {
            verified: (match attendance
                        record (get verified record)
                        false),
            audit-log: log
        }))

;; Retrieves current treasury balance
(define-read-only (get-treasury-balance)
    (var-get treasury-balance))

;; Validates text doesn't have leading or trailing whitespace
(define-private (is-valid-text-format (text (string-ascii 200)))
    (let ((text-length (len text)))
        (and
            (> text-length u0)
            (not (is-eq (unwrap-panic (element-at text u0)) " "))
            (not (is-eq (unwrap-panic (element-at text (- text-length u1))) " ")))))

;; Creates a new event with specified parameters
;; Only callable by contract owner
;; Returns the new event identifier
(define-public (create-event 
    (title (string-ascii 50)) 
    (description (string-ascii 200))
    (start-block uint)
    (duration-blocks uint)
    (base-reward uint)
    (bonus-reward uint)
    (min-participation uint))
    (let ((new-event-id (+ (var-get event-id-counter) u1))
          (end-block (+ start-block duration-blocks))
          (current-block block-height)
          (title-len (len title))
          (desc-len (len description)))
        (begin
            ;; Verify caller is contract owner
            (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-UNAUTHORIZED-ACCESS)

            ;; Validate title length and format
            (asserts! (and (>= title-len min-title-length)
                          (<= title-len max-title-length)
                          (is-valid-text-format title))
                     ERR-INVALID-EVENT-TITLE)

            ;; Validate description length and format
            (asserts! (and (>= desc-len min-description-length)
                          (<= desc-len max-description-length)
                          (is-valid-text-format description))
                     ERR-INVALID-EVENT-DESCRIPTION)

            ;; Validate event duration is within allowed range
            (asserts! (and (>= duration-blocks min-event-duration-blocks) 
                          (<= duration-blocks max-event-duration-blocks)) 
                     ERR-INVALID-DURATION-RANGE)

            ;; Ensure event starts in the future
            (asserts! (> start-block current-block) 
                     ERR-INVALID-START-TIME)

            ;; Validate reward amounts
            (asserts! (and (<= base-reward max-reward-per-participant)
                          (<= bonus-reward max-reward-per-participant)
                          (> base-reward u0))
                     ERR-INVALID-REWARD-CONFIGURATION)

            ;; Validate minimum participation duration
            (asserts! (and (> min-participation u0)
                          (<= min-participation duration-blocks))
                     ERR-INVALID-MINIMUM-PARTICIPATION)

            ;; Store event configuration
            (map-set events new-event-id
                {
                    title: title,
                    description: description,
                    start-block: start-block,
                    end-block: end-block,
                    base-reward: base-reward,
                    bonus-reward: bonus-reward,
                    min-attendance-blocks: min-participation,
                    organizer: tx-sender,
                    active: true
                })

            ;; Increment event counter
            (var-set event-id-counter new-event-id)
            (ok new-event-id))))

;; Deactivates an event to prevent further participation
;; Only callable by contract owner
(define-public (deactivate-event (event-id uint))
    (let ((event (unwrap! (get-event event-id) ERR-EVENT-NOT-FOUND)))
        (begin
            ;; Verify caller is contract owner
            (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-UNAUTHORIZED-ACCESS)
            
            ;; Confirm event is currently active
            (asserts! (get active event) ERR-EVENT-ALREADY-DEACTIVATED)
            
            ;; Set event to inactive
            (map-set events event-id
                (merge event { active: false }))
            (ok true))))

;; Records participant check-in for an event
;; Participants can only check in once per event
(define-public (check-in (event-id uint))
    (let ((event (unwrap! (get-event event-id) ERR-EVENT-NOT-FOUND)))
        (begin
            ;; Verify event is active
            (asserts! (get active event) ERR-EVENT-EXPIRED)
            
            ;; Ensure event has started
            (asserts! (>= block-height (get start-block event)) ERR-EVENT-NOT-FINISHED)
            
            ;; Ensure event hasn't ended
            (asserts! (< block-height (get end-block event)) ERR-EVENT-EXPIRED)
            
            ;; Verify no existing check-in
            (asserts! (is-none (get-attendance event-id tx-sender)) ERR-DUPLICATE-EVENT-REGISTRATION)
            
            ;; Create attendance record
            (map-set attendance-records
                { event-id: event-id, participant: tx-sender }
                {
                    check-in-block: block-height,
                    check-out-block: u0,
                    attendance-duration: u0,
                    verified: false
                })
            (ok true))))

;; Records participant check-out and calculates attendance duration
;; Returns the total blocks attended
(define-public (check-out (event-id uint))
    (let ((attendance (unwrap! (get-attendance event-id tx-sender) ERR-EVENT-NOT-FOUND))
          (event (unwrap! (get-event event-id) ERR-EVENT-NOT-FOUND)))
        (begin
            ;; Verify event is active
            (asserts! (get active event) ERR-EVENT-EXPIRED)
            
            ;; Ensure check-out is after check-in
            (asserts! (> block-height (get check-in-block attendance)) ERR-INVALID-DURATION-RANGE)
            
            ;; Calculate attendance duration
            (let ((duration (- block-height (get check-in-block attendance))))
                ;; Update attendance record with check-out data
                (map-set attendance-records
                    { event-id: event-id, participant: tx-sender }
                    {
                        check-in-block: (get check-in-block attendance),
                        check-out-block: block-height,
                        attendance-duration: duration,
                        verified: false
                    })
                (ok duration)))))

;; Verifies a participant's attendance at an event
;; Only callable by authorized verifiers
;; Verifiers cannot verify their own attendance
(define-public (verify-attendance (event-id uint) (participant principal))
    (let ((attendance (unwrap! (get-attendance event-id participant) ERR-EVENT-NOT-FOUND))
          (event (unwrap! (get-event event-id) ERR-EVENT-NOT-FOUND)))
        (begin
            ;; Verify caller is authorized
            (asserts! (is-verifier tx-sender) ERR-UNAUTHORIZED-ACCESS)
            
            ;; Confirm event is active
            (asserts! (get active event) ERR-EVENT-CURRENTLY-INACTIVE)
            
            ;; Prevent self-verification
            (asserts! (not (is-eq participant tx-sender)) ERR-INVALID-PARTICIPANT-ADDRESS)
            
            ;; Ensure not already verified
            (asserts! (not (get verified attendance)) ERR-ATTENDANCE-ALREADY-VERIFIED)
            
            ;; Confirm valid check-in exists
            (asserts! (> (get check-in-block attendance) u0) ERR-MISSING-CHECK-IN-RECORD)

            ;; Mark attendance as verified
            (map-set attendance-records
                { event-id: event-id, participant: participant }
                (merge attendance { verified: true }))

            ;; Create verification audit log
            (map-set verification-logs
                { event-id: event-id, participant: participant }
                {
                    verifier: tx-sender,
                    verified-at-block: block-height
                })
            (ok true))))

;; Distributes rewards to verified participants after event ends
;; Automatically calculates tiered rewards based on attendance
;; Returns total reward amount transferred
(define-public (claim-reward (event-id uint))
    (let ((event (unwrap! (get-event event-id) ERR-EVENT-NOT-FOUND))
          (attendance (unwrap! (get-attendance event-id tx-sender) ERR-EVENT-NOT-FOUND)))
        (begin
            ;; Verify event has ended
            (asserts! (> block-height (get end-block event)) ERR-EVENT-NOT-FINISHED)
            
            ;; Confirm attendance is verified
            (asserts! (get verified attendance) ERR-UNAUTHORIZED-ACCESS)
            
            ;; Ensure reward not already claimed
            (asserts! (is-none (get-claim event-id tx-sender)) ERR-REWARD-ALREADY-CLAIMED)

            ;; Calculate reward based on attendance duration
            (let ((base-amount (get base-reward event))
                  (bonus-amount (if (>= (get attendance-duration attendance)
                                      (get min-attendance-blocks event))
                                  (get bonus-reward event)
                                  u0))
                  (total-reward (+ base-amount bonus-amount)))

                ;; Verify sufficient treasury funds
                (asserts! (<= total-reward (var-get treasury-balance)) ERR-INSUFFICIENT-TREASURY-BALANCE)
                
                ;; Transfer reward to participant
                (try! (as-contract (stx-transfer? total-reward tx-sender tx-sender)))
                
                ;; Update treasury balance
                (var-set treasury-balance (- (var-get treasury-balance) total-reward))

                ;; Record claim
                (map-set reward-claims
                    { event-id: event-id, participant: tx-sender }
                    {
                        amount-claimed: total-reward,
                        claimed-at-block: block-height,
                        reward-tier: (if (> bonus-amount u0) u2 u1)
                    })
                (ok total-reward)))))

;; Grants verification privileges to a principal
;; Only callable by contract owner
(define-public (add-verifier (verifier principal))
    (begin
        ;; Verify caller is contract owner
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-UNAUTHORIZED-ACCESS)
        
        ;; Prevent adding burn address
        (asserts! (not (is-eq verifier burn-address)) ERR-INVALID-PRINCIPAL-ADDRESS)
        
        ;; Ensure not already authorized
        (asserts! (not (default-to false (map-get? authorized-verifiers verifier))) ERR-VERIFIER-ALREADY-AUTHORIZED)
        
        ;; Add to authorized verifiers
        (map-set authorized-verifiers verifier true)
        (ok true)))

;; Revokes verification privileges from a principal
;; Only callable by contract owner
(define-public (remove-verifier (verifier principal))
    (begin
        ;; Verify caller is contract owner
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-UNAUTHORIZED-ACCESS)
        
        ;; Prevent operations on burn address
        (asserts! (not (is-eq verifier burn-address)) ERR-INVALID-PRINCIPAL-ADDRESS)
        
        ;; Ensure currently authorized
        (asserts! (default-to false (map-get? authorized-verifiers verifier)) ERR-VERIFIER-NOT-AUTHORIZED)
        
        ;; Remove from authorized verifiers
        (map-set authorized-verifiers verifier false)
        (ok true)))

;; Deposits STX into the reward treasury
;; Callable by anyone wishing to fund rewards
(define-public (fund-treasury (amount uint))
    (begin
        ;; Validate deposit amount is positive
        (asserts! (> amount u0) ERR-INVALID-DEPOSIT-AMOUNT)
        
        ;; Verify sender has sufficient balance
        (asserts! (<= amount (stx-get-balance tx-sender)) ERR-INVALID-DEPOSIT-AMOUNT)
        
        ;; Transfer STX to contract
        (let ((transfer-result (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))))
            (begin
                ;; Update treasury balance
                (var-set treasury-balance (+ (var-get treasury-balance) amount))
                (ok true)))))

;; Withdraws STX from the reward treasury
;; Only callable by contract owner
(define-public (withdraw-from-treasury (amount uint))
    (begin
        ;; Verify caller is contract owner
        (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-UNAUTHORIZED-ACCESS)
        
        ;; Ensure sufficient treasury balance
        (asserts! (<= amount (var-get treasury-balance)) ERR-INSUFFICIENT-TREASURY-BALANCE)
        
        ;; Transfer STX to owner
        (try! (as-contract (stx-transfer? amount tx-sender tx-sender)))
        
        ;; Update treasury balance
        (var-set treasury-balance (- (var-get treasury-balance) amount))
        (ok true)))
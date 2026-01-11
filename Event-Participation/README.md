# Event Attendance Verification and Rewards Protocol

A decentralized smart contract for managing event attendance tracking and automated cryptocurrency reward distribution on the Stacks blockchain.

## Overview

This protocol enables event organizers to create time-bound events with configurable reward structures. Participants can check in and out of events, have their attendance verified by authorized validators, and claim cryptocurrency rewards based on their participation duration.

## Key Features

- Decentralized event creation and management
- Check-in and check-out attendance tracking
- Multi-tier reward system based on attendance duration
- Authorized verifier system for attendance validation
- Comprehensive audit trail for all verifications
- Treasury management for reward distribution
- Protection against duplicate claims and fraud

## Contract Architecture

### Data Structures

**Events Map**
Stores event configuration including title, description, time bounds, reward amounts, minimum attendance requirements, and active status.

**Attendance Records Map**
Tracks participant check-in/check-out times, calculated attendance duration, and verification status.

**Verification Logs Map**
Maintains audit trail of who verified each attendance record and when.

**Reward Claims Map**
Records claimed rewards to prevent duplicate distributions, including amount, timestamp, and reward tier.

**Authorized Verifiers Map**
Registry of principals with permission to verify attendance.

### Key Constants

- Maximum event duration: 52,560 blocks (approximately 365 days)
- Minimum event duration: 144 blocks (approximately 1 day)
- Maximum reward per participant: 1,000,000,000,000 units
- Title length: 3-50 characters
- Description length: 10-200 characters

## Core Functions

### Event Management

**create-event**
```clarity
(create-event title description start-block duration-blocks base-reward bonus-reward min-participation)
```
Creates a new event with specified parameters. Only callable by contract owner. Returns unique event identifier.

**deactivate-event**
```clarity
(deactivate-event event-id)
```
Deactivates an event to prevent further participation. Only callable by contract owner.

### Attendance Tracking

**check-in**
```clarity
(check-in event-id)
```
Records participant check-in for an active event. Can only be called once per participant per event during the event window.

**check-out**
```clarity
(check-out event-id)
```
Records participant check-out and calculates total attendance duration. Returns duration in blocks.

### Verification

**verify-attendance**
```clarity
(verify-attendance event-id participant)
```
Verifies a participant's attendance. Only callable by authorized verifiers. Creates audit log entry. Verifiers cannot verify their own attendance.

**add-verifier**
```clarity
(add-verifier verifier)
```
Grants verification privileges to a principal. Only callable by contract owner.

**remove-verifier**
```clarity
(remove-verifier verifier)
```
Revokes verification privileges. Only callable by contract owner.

### Reward Distribution

**claim-reward**
```clarity
(claim-reward event-id)
```
Distributes rewards to verified participants after event ends. Automatically calculates tiered rewards:
- Tier 1: Base reward only
- Tier 2: Base reward plus bonus reward (if minimum attendance threshold met)

### Treasury Management

**fund-treasury**
```clarity
(fund-treasury amount)
```
Deposits STX into the reward treasury. Callable by anyone.

**withdraw-from-treasury**
```clarity
(withdraw-from-treasury amount)
```
Withdraws STX from treasury. Only callable by contract owner.

## Read-Only Functions

- `get-owner`: Returns current contract owner
- `get-event`: Retrieves event details by identifier
- `get-attendance`: Retrieves attendance record for participant
- `get-claim`: Retrieves reward claim record
- `is-verifier`: Checks if principal is authorized verifier
- `event-exists`: Checks if event exists
- `can-verify-attendance`: Determines if attendance is verifiable
- `get-verification-log`: Retrieves verification audit information
- `get-verification-status`: Returns comprehensive verification status
- `get-treasury-balance`: Returns current treasury balance

## Usage Workflow

1. **Event Creation**: Contract owner creates event with reward configuration
2. **Treasury Funding**: Anyone can fund the treasury to support reward distribution
3. **Participant Check-in**: Users check in during the event window
4. **Participant Check-out**: Users check out to finalize attendance duration
5. **Attendance Verification**: Authorized verifiers confirm legitimate participation
6. **Reward Distribution**: Verified participants claim rewards after event ends

## Error Codes

### Access Control (100-104, 1002-1004)
- ERR-UNAUTHORIZED-ACCESS (u100): Caller lacks required permissions
- ERR-INVALID-PRINCIPAL-ADDRESS (u1002): Invalid or burn address provided
- ERR-VERIFIER-ALREADY-AUTHORIZED (u1003): Verifier already exists
- ERR-VERIFIER-NOT-AUTHORIZED (u1004): Verifier not in registry

### Reward Distribution (101, 104, 106)
- ERR-REWARD-ALREADY-CLAIMED (u101): Duplicate claim attempt
- ERR-NO-REWARD-AVAILABLE (u104): No eligible reward
- ERR-INSUFFICIENT-TREASURY-BALANCE (u106): Treasury lacks funds

### Event Lifecycle (102-103, 105, 108, 120, 1006)
- ERR-EVENT-NOT-FINISHED (u102): Event still in progress
- ERR-EVENT-EXPIRED (u103): Event has ended
- ERR-EVENT-NOT-FOUND (u105): Event does not exist
- ERR-DUPLICATE-EVENT-REGISTRATION (u108): Already checked in
- ERR-EVENT-CURRENTLY-INACTIVE (u120): Event is deactivated
- ERR-EVENT-ALREADY-DEACTIVATED (u1006): Event already inactive

### Event Validation (107, 110-112, 2000-2002)
- ERR-INVALID-DURATION-RANGE (u107): Duration outside allowed range
- ERR-INVALID-START-TIME (u110): Start time not in future
- ERR-INVALID-REWARD-CONFIGURATION (u111): Invalid reward amounts
- ERR-INVALID-MINIMUM-PARTICIPATION (u112): Invalid min attendance
- ERR-INVALID-EVENT-TITLE (u2000): Title fails validation
- ERR-INVALID-EVENT-DESCRIPTION (u2001): Description fails validation
- ERR-INVALID-TEXT-FORMAT (u2002): Text has invalid formatting

### Attendance Verification (121-123)
- ERR-MISSING-CHECK-IN-RECORD (u121): No check-in exists
- ERR-ATTENDANCE-ALREADY-VERIFIED (u122): Already verified
- ERR-INVALID-PARTICIPANT-ADDRESS (u123): Invalid participant or self-verification

### Treasury Operations (1005, 1007)
- ERR-INVALID-DEPOSIT-AMOUNT (u1005): Invalid deposit amount
- ERR-TRANSFER-OPERATION-FAILED (u1007): Transfer failed

## Security Features

- Owner-only administrative functions
- Authorized verifier system prevents fraudulent verification
- Self-verification prevention
- Duplicate claim protection
- Treasury balance validation before transfers
- Event time window enforcement
- Text validation to prevent malformed data
- Burn address protection

## Block Time Assumptions

The contract assumes approximately 10 minutes per block for time calculations:
- 1 day ≈ 144 blocks
- 365 days ≈ 52,560 blocks

Adjust durations accordingly based on actual network block times.
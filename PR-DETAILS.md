## Summary

This PR introduces the node-manager smart contract, a comprehensive Layer 2 node platform that leverages blockchain technology for improved transparency and automation. The contract provides complete node lifecycle management, state control, and access permissions for Layer 2 operations.

## Changes

### Smart Contract: node-manager

A complete Clarity smart contract implementing Layer 2 node management with the following capabilities:

**Node Registration & Lifecycle:**
- Register nodes with endpoint, stake, version, and region metadata
- Activate registered nodes to begin operations
- Pause and resume nodes for maintenance
- Decommission nodes with cooldown period protection
- Track node registration and last update timestamps

**State Management:**
- Five distinct node states (inactive, active, paused, slashed, decommissioned)
- State transition validation for security
- Real-time state updates with block height tracking
- Comprehensive state history

**Performance Tracking:**
- Record request success/failure rates
- Calculate and maintain uptime scores
- Track total and failed requests per node
- Monitor node performance metrics

**Access Control & Permissions:**
- Operator-based node management
- Granular permissions (update, pause) per address
- Admin authorization for privileged operations
- Permission delegation system

**Operator Management:**
- Multi-node support (up to 10 nodes per operator)
- Track total nodes, active nodes, and total stake
- Operator reputation system
- Indexed node lookup by operator

**Economic & Security Features:**
- Configurable minimum stake requirements (default: 1,000,000)
- Slashing mechanism for misbehaving nodes (10% default)
- Stake tracking and validation
- Cooldown period for decommissioning (144 blocks ≈ 24 hours)

**Administrative Functions:**
- Update minimum stake requirements
- Authorize/revoke admin privileges
- Global configuration management

## Technical Details

- **Language**: Clarity
- **Lines of Code**: 421
- **Contract Functions**: 13 public, 9 read-only, 4 private
- **Data Structures**: 7 maps for nodes, operators, permissions, metadata, and decommission tracking
- **State Machine**: 5 states with validated transitions

## Testing

Contract passes Clarinet syntax validation with zero errors.

## Security Considerations

- Minimum stake enforcement prevents spam registrations
- State transition validation ensures proper lifecycle management
- Permission checks protect node operations
- Cooldown periods prevent rapid stake manipulation
- Operator limits prevent resource exhaustion
- Slashing mechanism disincentivizes malicious behavior

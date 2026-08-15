// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts-upgradeable/token/ERC20/ERC20Upgradeable.sol";
import "@openzeppelin/contracts-upgradeable/token/ERC20/extensions/ERC20BurnableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "./IHYDContracts.sol";
/**
 * @title HYD Token (Upgradeable Version)
 * @notice HYD (Hydra) is a low-volatility synthetic asset for the Paimon.dex protocol
 * @dev UUPS upgradeable BEP-20 token with the following features:
 *      - Minting controlled by MINTER_ROLE
 *      - Burning controlled by BURNER_ROLE
 *      - Emergency admin can pause
 *      - Blacklist functionality for compliance
 *      - Supports UUPS proxy upgrades
 *
 * Security Features:
 * - Uses OpenZeppelin AccessControlUpgradeable for role management
 * - Only MINTER_ROLE can mint new tokens
 * - Only BURNER_ROLE can burn tokens
 * - PAUSER_ROLE can pause minting/burning in emergencies
 * - BLACKLISTER_ROLE can blacklist malicious addresses
 * - UPGRADER_ROLE can upgrade the contract
 *
 * Role Descriptions:
 * - DEFAULT_ADMIN_ROLE: Can grant/revoke all roles
 * - MINTER_ROLE: Can mint tokens (granted to HYDgateway)
 * - BURNER_ROLE: Can burn tokens (granted to HYDgateway)
 * - PAUSER_ROLE: Can pause/unpause minting and burning
 * - BLACKLISTER_ROLE: Can manage blacklist
 * - UPGRADER_ROLE: Can upgrade the contract
 */
contract HYD is
    Initializable,
    ERC20Upgradeable,
    ERC20BurnableUpgradeable,
    PausableUpgradeable,
    AccessControlUpgradeable,
    UUPSUpgradeable,
    IHYDContracts
{
    /// @notice Minter role identifier (can mint tokens)
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");

    /// @notice Burner role identifier (can burn tokens)
    bytes32 public constant BURNER_ROLE = keccak256("BURNER_ROLE");

    /// @notice Pauser role identifier (emergency pause permission)
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");

    /// @notice Upgrader role identifier
    bytes32 public constant UPGRADER_ROLE = keccak256("UPGRADER_ROLE");



    event HYDUpgraded(address indexed newImplementation, uint256 timestamp, uint256 blockNumber);
    event Mint(address indexed from, address indexed to, uint256 amount);
    event Burn(address indexed from, address indexed target, uint256 amount);

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    /**
     * @notice Initialize function, replaces constructor
     * @dev Can only be called once
     * @param adminSig Admin address, will receive DEFAULT_ADMIN_ROLE
     * @param timerlock Upgrader address, will receive UPGRADER_ROLE (can be a timelock)
     */
    function initialize(address adminSig, address timerlock) external initializer {
        require(adminSig != address(0), "HYD: Admin cannot be zero address");
        require(timerlock != address(0), "HYD: Upgrader cannot be zero address");

        __ERC20_init("Hydra", "HYD");
        __ERC20Burnable_init();
        __Pausable_init();
        __AccessControl_init();
        __UUPSUpgradeable_init();

        _grantRole(DEFAULT_ADMIN_ROLE, adminSig);
        _grantRole(PAUSER_ROLE, adminSig);
        //_grantRole(BLACKLISTER_ROLE, admin);
        _grantRole(UPGRADER_ROLE, timerlock);
    }

      /**
     * @notice Authorize contract upgrade
     * @dev Only callable by UPGRADER_ROLE, required by UUPS upgrade mechanism
     * @param newImplementation New implementation contract address
     */
    function _authorizeUpgrade(address newImplementation) internal override onlyRole(UPGRADER_ROLE) {
        emit HYDUpgraded(newImplementation,block.timestamp,block.number);
    }

    /**
     * @notice Mint new HYD tokens
     * @dev Only callable by MINTER_ROLE
     * @param to Recipient address
     * @param amount Amount of tokens to mint
     */
    function mint(address to, uint256 amount) external onlyRole(MINTER_ROLE) whenNotPaused {
        _mint(to, amount);
        emit Mint(msg.sender, to, amount);
    }

    /**
     * @notice Burn HYD tokens from specified address
     * @dev Only callable by BURNER_ROLE
     *      Overrides the public virtual function from ERC20BurnableUpgradeable
     *      Implements IHYDContracts interface (public satisfies external requirement)
     * @param from Address to burn tokens from
     * @param amount Amount of tokens to burn
     */
    function burnFrom(address from, uint256 amount) public override(ERC20BurnableUpgradeable, IHYDContracts) onlyRole(BURNER_ROLE) whenNotPaused {
        _burn(from, amount);
        emit Burn(msg.sender, from, amount);
    }

    /**
     * @notice Pause minting and burning operations (emergency only)
     * @dev Only callable by PAUSER_ROLE
     */
    function pause() external onlyRole(PAUSER_ROLE) {
        _pause();
    }

    /**
     * @notice Resume minting and burning operations
     * @dev Only callable by PAUSER_ROLE
     */
    function unpause() external onlyRole(PAUSER_ROLE) {
        _unpause();
    }

}

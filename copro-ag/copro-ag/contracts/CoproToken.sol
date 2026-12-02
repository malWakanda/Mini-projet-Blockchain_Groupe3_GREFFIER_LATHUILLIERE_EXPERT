// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @dev Ce que le jeton a besoin de savoir du registre.
interface IRegistreCopro {
    function moduleVote() external view returns (address);
    function estCoproprietaire(address wallet) external view returns (bool);
}

/**
 * @title CoproToken
 * @notice Jeton de vote de la copropriete (0 decimale).
 *         Il n'est pas cessible : seuls l'emission, la destruction, le depot
 *         pour un vote et la restitution sont possibles.
 */
contract CoproToken is ERC20 {
    /// @notice Registre qui a deploye ce jeton. Seul a pouvoir emettre et detruire.
    IRegistreCopro public immutable registre;

    error AppelantNonAutorise(address appelant);
    error TransfertInterdit(address de, address vers);

    modifier onlyRegistre() {
        if (msg.sender != address(registre)) revert AppelantNonAutorise(msg.sender);
        _;
    }

    constructor(string memory nom, string memory symbole) ERC20(nom, symbole) {
        registre = IRegistreCopro(msg.sender);
    }

    /// @notice 1 jeton = 1 voix, indivisible.
    function decimals() public pure override returns (uint8) {
        return 0;
    }

    function emettre(address vers, uint256 montant) external onlyRegistre {
        _mint(vers, montant);
    }

    function detruire(address de, uint256 montant) external onlyRegistre {
        _burn(de, montant);
    }

    /// @notice Depose les jetons d'un votant sur le module de vote actif.
    /// @dev Evite le double appel approve + transferFrom : le vote tient en une transaction.
    function verrouiller(address votant, uint256 montant) external {
        if (msg.sender != registre.moduleVote()) revert AppelantNonAutorise(msg.sender);
        _transfer(votant, msg.sender, montant);
    }

    /**
     * @dev Point de passage de tous les mouvements de jetons.
     *      Hors emission et destruction, un transfert n'est accepte que s'il est
     *      declenche par le module de vote actif, entre lui et une adresse whitelistee.
     */
    function _update(address de, address vers, uint256 montant) internal override {
        if (de != address(0) && vers != address(0)) {
            address module = registre.moduleVote();
            bool depot = msg.sender == module && vers == module && registre.estCoproprietaire(de);
            bool retour = msg.sender == module && de == module && registre.estCoproprietaire(vers);
            if (!depot && !retour) revert TransfertInterdit(de, vers);
        }
        super._update(de, vers, montant);
    }
}

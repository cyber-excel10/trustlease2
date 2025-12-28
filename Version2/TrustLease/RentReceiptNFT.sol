// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import "@openzeppelin/contracts/token/ERC721/extensions/ERC721URIStorage.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/Strings.sol";
import "@openzeppelin/contracts/utils/Base64.sol";

/**
 * @title RentReceiptNFT
 * @dev ERC-721 NFT for tamper-proof rent payment receipts
 * @notice Each rent payment mints a unique NFT receipt to the tenant
 */
contract RentReceiptNFT is ERC721, ERC721URIStorage, Ownable {
    using Strings for uint256;
    
    struct Receipt {
        address tenant;
        uint256 propertyId;
        uint256 amount;
        uint256 paymentTimestamp;
        uint256 leaseMonth;
    }
    
   
    uint256 public receiptCounter;
    address public rentalAgreementContract;
    
    // Mapping from receipt ID to Receipt data
    mapping(uint256 => Receipt) public receipts;
    
    // Mapping from tenant to their receipt IDs
    mapping(address => uint256[]) public tenantReceipts;
    
    // Events
    event ReceiptMinted(
        uint256 indexed receiptId,
        address indexed tenant,
        uint256 indexed propertyId,
        uint256 amount,
        uint256 timestamp
    );
    
    /**
     * @dev Constructor
     */
    constructor() ERC721("TrustLease Rent Receipt", "TLRR") Ownable(msg.sender) {
    receiptCounter = 1;
}
    
    /**
     * @notice Set the RentalAgreement contract address
     * @param _rentalAgreementContract Address of the RentalAgreement contract
     */
    function setRentalAgreementContract(address _rentalAgreementContract) external onlyOwner {
        require(_rentalAgreementContract != address(0), "Invalid address");
        require(rentalAgreementContract == address(0), "Already set");
        rentalAgreementContract = _rentalAgreementContract;
    }
    
    /**
     * @notice Mint a rent receipt NFT
     * @param _tenant Address of the tenant
     * @param _propertyId ID of the property
     * @param _amount Amount paid
     * @param _leaseMonth Lease month/period
     */
    function mintReceipt(
        address _tenant,
        uint256 _propertyId,
        uint256 _amount,
        uint256 _leaseMonth
    ) external returns (uint256) {
        require(
            msg.sender == rentalAgreementContract,
            "Only RentalAgreement contract can mint"
        );
        require(_tenant != address(0), "Invalid tenant address");
        require(_amount > 0, "Amount must be greater than 0");
        
        uint256 newReceiptId = receiptCounter++;
        
        receipts[newReceiptId] = Receipt({
            tenant: _tenant,
            propertyId: _propertyId,
            amount: _amount,
            paymentTimestamp: block.timestamp,
            leaseMonth: _leaseMonth
        });
        
        tenantReceipts[_tenant].push(newReceiptId);
        
        _safeMint(_tenant, newReceiptId);
        
        string memory  receiptURI = _generateTokenURI(newReceiptId);
        _setTokenURI(newReceiptId, receiptURI);
        
        emit ReceiptMinted(
            newReceiptId,
            _tenant,
            _propertyId,
            _amount,
            block.timestamp
        );
        
        return newReceiptId;
    }
    
    /**
     * @dev Generate on-chain metadata for the NFT
     * @param _receiptId ID of the receipt
     * @return string Base64 encoded JSON metadata
     */
    function _generateTokenURI(uint256 _receiptId) internal view returns (string memory) {
        Receipt memory receipt = receipts[_receiptId];
        
        string memory json = string(
            abi.encodePacked(
                '{"name": "TrustLease Rent Receipt #',
                _receiptId.toString(),
                '",',
                '"description": "Tamper-proof proof of rent payment on TrustLease",',
                '"attributes": [',
                '{"trait_type": "Tenant", "value": "',
                _addressToString(receipt.tenant),
                '"},',
                '{"trait_type": "Property ID", "value": "',
                receipt.propertyId.toString(),
                '"},',
                '{"trait_type": "Amount Paid (Wei)", "value": "',
                receipt.amount.toString(),
                '"},',
                '{"trait_type": "Payment Timestamp", "value": "',
                receipt.paymentTimestamp.toString(),
                '"},',
                '{"trait_type": "Lease Month", "value": "',
                receipt.leaseMonth.toString(),
                '"}',
                ']}'
            )
        );
        
        string memory base64Json = Base64.encode(bytes(json));
        return string(abi.encodePacked("data:application/json;base64,", base64Json));
    }
    
    /**
     * @dev Convert address to string
     * @param _addr Address to convert
     * @return string String representation of address
     */
    function _addressToString(address _addr) internal pure returns (string memory) {
        bytes memory data = abi.encodePacked(_addr);
        bytes memory alphabet = "0123456789abcdef";
        
        bytes memory str = new bytes(42);
        str[0] = '0';
        str[1] = 'x';
        
        for (uint256 i = 0; i < 20; i++) {
            str[2 + i * 2] = alphabet[uint8(data[i] >> 4)];
            str[3 + i * 2] = alphabet[uint8(data[i] & 0x0f)];
        }
        
        return string(str);
    }
    
/**
 * @notice Get receipt details
 * @param _receiptId ID of the receipt
 * @return tenant The tenant who received the receipt
 * @return propertyId The ID of the associated property
 * @return amount The rent amount paid in wei
 * @return paymentTimestamp Timestamp when payment was made
 * @return leaseMonth The lease month/period
 */
    function getReceipt(uint256 _receiptId) 
    external 
    view 
    returns (
        address tenant,
        uint256 propertyId,
        uint256 amount,
        uint256 paymentTimestamp,
        uint256 leaseMonth
    ) 
{
    require(_receiptId > 0 && _receiptId < receiptCounter, "Receipt does not exist");
    Receipt memory receipt = receipts[_receiptId];
    return (
        receipt.tenant,
        receipt.propertyId,
        receipt.amount,
        receipt.paymentTimestamp,
        receipt.leaseMonth
    );
}
    
    /**
     * @notice Get all receipt IDs for a tenant
     * @param _tenant Address of the tenant
     * @return Array of receipt IDs
     */
    function getTenantReceipts(address _tenant) external view returns (uint256[] memory) {
        return tenantReceipts[_tenant];
    }
    
    /**
     * @notice Get total number of receipts minted
     * @return uint256 Total receipt count
     */
    function getTotalReceipts() external view returns (uint256) {
        return receiptCounter;
    }
    
    /**
     * @dev Override required by Solidity for multiple inheritance
     */
    function tokenURI(uint256 tokenId)
        public
        view
        override(ERC721, ERC721URIStorage)
        returns (string memory)
    {
        return super.tokenURI(tokenId);
    }
    
    /**
     * @dev Override required by Solidity for multiple inheritance
     */
    function supportsInterface(bytes4 interfaceId)
        public
        view
        override(ERC721, ERC721URIStorage)
        returns (bool)
    {
        return super.supportsInterface(interfaceId);
    }
}
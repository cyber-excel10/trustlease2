// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/security/ReentrancyGuard.sol";

/**
 * @title LandlordRegistry
 * @dev Manages landlord verification and registration
 * @notice Only verified landlords can list properties on TrustLease
 */
contract LandlordRegistry is Ownable, ReentrancyGuard {
    
    struct Landlord {
        bool isVerified;
        bytes32 documentHash; // IPFS hash or SHA256 of verification documents
        uint256 registrationDate;
        uint256 listingCount;
    }
    
    // Mapping from landlord address to their profile
    mapping(address => Landlord) public landlords;
    
    // this track all registered landlords
    address[] public landlordList;

    address public propertyListingContract;
    
    // Events
    event LandlordRegistered(
        address indexed landlordAddress,
        bytes32 documentHash,
        uint256 timestamp
    );
    
    event LandlordVerified(
        address indexed landlordAddress,
        uint256 timestamp
    );
    
    event LandlordUnverified(
        address indexed landlordAddress,
        uint256 timestamp
    );
    
    event ListingCountUpdated(
        address indexed landlordAddress,
        uint256 newCount
    );
    
    event PropertyListingContractSet(address newAddress);

    modifier onlyPropertyListing() {
    require(msg.sender == propertyListingContract, "Only PropertyListing can call");
    _;
}
    /**
     * @dev Constructor sets the contract deployer as owner
     */
    constructor() Ownable(msg.sender) {}
    
    /**
     * @notice Register as a landlord with verification documents
     * @param _documentHash Hash of identity or property verification documents
     */
    function registerLandlord(bytes32 _documentHash) external nonReentrant {
        require(_documentHash != bytes32(0), "Document hash cannot be empty");
        require(!landlords[msg.sender].isVerified, "Already registered");
        require(landlords[msg.sender].registrationDate == 0, "Already registered");
        
        landlords[msg.sender] = Landlord({
            isVerified: false,
            documentHash: _documentHash,
            registrationDate: block.timestamp,
            listingCount: 0
        });
        
        landlordList.push(msg.sender);
        
        emit LandlordRegistered(msg.sender, _documentHash, block.timestamp);
    }
    
    /**
     * @notice Verify a landlord only owner or admin can call
     * @param _landlordAddress Address of the landlord to verify
     */
    function verifyLandlord(address _landlordAddress) external onlyOwner {
        require(_landlordAddress != address(0), "Invalid address");
        require(landlords[_landlordAddress].registrationDate > 0, "Landlord not registered");
        require(!landlords[_landlordAddress].isVerified, "Already verified");
        
        landlords[_landlordAddress].isVerified = true;
        
        emit LandlordVerified(_landlordAddress, block.timestamp);
    }
    
    /**
     * @notice Revoke landlord verification
     * @param _landlordAddress Address of the landlord to unverify
     */
    function unverifyLandlord(address _landlordAddress) external onlyOwner {
        require(_landlordAddress != address(0), "Invalid address");
        require(landlords[_landlordAddress].isVerified, "Not verified");
        
        landlords[_landlordAddress].isVerified = false;
        
        emit LandlordUnverified(_landlordAddress, block.timestamp);
    }
    
    /**
     * @notice Check if an address is a verified landlord
     * @param _landlordAddress Address to check
     * @return bool True if verified
     */
    function isVerifiedLandlord(address _landlordAddress) external view returns (bool) {
        return landlords[_landlordAddress].isVerified;
    }
    
    function setPropertyListingContract(address _newAddress) external onlyOwner {
    require(_newAddress != address(0), "Invalid address");
    propertyListingContract = _newAddress;
    emit PropertyListingContractSet(_newAddress);
}
    /**
     * @notice Increment listing count for a landlord this is called by PropertyListing contract
     * @param _landlordAddress Address of the landlord
     */
    function incrementListingCount(address _landlordAddress) external onlyPropertyListing {
        require(landlords[_landlordAddress].isVerified, "Landlord not verified");
        landlords[_landlordAddress].listingCount++;
        
        emit ListingCountUpdated(_landlordAddress, landlords[_landlordAddress].listingCount);
    }
    
/**
 * @notice Get landlord details
 * @param _landlordAddress Address of the landlord to query
 * @return isVerified Whether the landlord is currently verified
 * @return documentHash Hash of the submitted verification documents
 * @return registrationDate Timestamp when the landlord registered
 * @return listingCount Number of properties currently listed by this landlord
 */
    function getLandlordDetails(address _landlordAddress) 
        external 
        view 
        returns (
            bool isVerified,
            bytes32 documentHash,
            uint256 registrationDate,
            uint256 listingCount
        ) 
    {
        Landlord memory landlord = landlords[_landlordAddress];
        return (
            landlord.isVerified,
            landlord.documentHash,
            landlord.registrationDate,
            landlord.listingCount
        );
    }
    
    /**
     * @notice Get total number of registered landlords
     * @return uint256 Count of landlords
     */
    function getLandlordCount() external view returns (uint256) {
        return landlordList.length;
    }
    
    /**
     * @notice Get landlord address by index
     * @param _index Index in the landlord list
     * @return address Landlord address
     */
    function getLandlordByIndex(uint256 _index) external view returns (address) {
        require(_index < landlordList.length, "Index out of bounds");
        return landlordList[_index];
    }
}
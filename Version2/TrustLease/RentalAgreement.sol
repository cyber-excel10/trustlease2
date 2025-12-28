// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "@openzeppelin/contracts/security/ReentrancyGuard.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

interface IPropertyListing {
    function getProperty(uint256 _propertyId) external view returns (
        uint256 propertyId,
        address landlord,
        uint256 rentAmount,
        uint256 securityDeposit,
        uint256 leaseDuration,
        string memory propertyDetails,
        bool isActive,
        bool hasActiveTenant,
        uint256 createdAt
    );
    function isPropertyAvailable(uint256 _propertyId) external view returns (bool);
    function updateTenantStatus(uint256 _propertyId, bool _hasActiveTenant) external;
}

interface IRentReceiptNFT {
    function mintReceipt(
        address _tenant,
        uint256 _propertyId,
        uint256 _amount,
        uint256 _leaseMonth
    ) external returns (uint256);
}

/**
 * @title RentalAgreement
 * @dev Manages rental agreements with escrow payment logic
 * @notice Handles lease creation, rent payments, and security deposits
 */
contract RentalAgreement is Ownable, ReentrancyGuard {
     enum AgreementStatus {
        Pending,
        Active,
        Completed,
        Terminated
    }

    struct Agreement {
        uint256 agreementId;
        uint256 propertyId;
        address landlord;
        address tenant;
        uint256 rentAmount;
        uint256 securityDeposit;
        uint256 leaseDuration;
        uint256 leaseStartTime;
        uint256 leaseEndTime;
        AgreementStatus status;
        uint256 totalRentPaid;
        uint256 lastPaymentTime;
        bool depositReturned;
        bool depositReleased;
    }
    IPropertyListing public propertyListing;
    IRentReceiptNFT public rentReceiptNFT;

    uint256 public agreementCounter;

    mapping(uint256 => Agreement) public agreements;
    mapping(uint256 => uint256) public propertyToAgreement;
    mapping(address => uint256[]) public tenantAgreements;
    // escrow balance 
    mapping(uint256 => uint256) public escrowBalance;

     event AgreementCreated(
        uint256 indexed agreementId,
        uint256 indexed propertyId,
        address indexed tenant,
        address landlord,
        uint256 timestamp
    );
    
    event FundsDeposited(
        uint256 indexed agreementId,
        address indexed tenant,
        uint256 rentAmount,
        uint256 securityDeposit,
        uint256 timestamp
    );
    
    event LeaseActivated(
        uint256 indexed agreementId,
        uint256 leaseStartTime,
        uint256 leaseEndTime
    );
    
    event RentPaid(
        uint256 indexed agreementId,
        address indexed tenant,
        uint256 amount,
        uint256 timestamp
    );
    
    event RentReleased(
        uint256 indexed agreementId,
        address indexed landlord,
        uint256 amount,
        uint256 timestamp
    );
    
    event DepositReturned(
        uint256 indexed agreementId,
        address indexed tenant,
        uint256 amount,
        uint256 timestamp
    );
    
    event DepositReleasedToLandlord(
        uint256 indexed agreementId,
        address indexed landlord,
        uint256 amount,
        uint256 timestamp
    );
    
    event LeaseCompleted(
        uint256 indexed agreementId,
        uint256 timestamp
    );

    event EmergencyWithdrawal(
    uint256 indexed agreementId,
    uint256 amount,
    uint256 timestamp
);

    /**
     * @dev Constructor sets the PropertyListing contract address
     * @param _propertyListing Address of the PropertyListing contract
     */
    constructor(address _propertyListing) Ownable(msg.sender) {
        require(_propertyListing != address(0), "Invalid property listing address");
        propertyListing = IPropertyListing(_propertyListing);
        agreementCounter = 1;
    }
    
    /**
     * @notice Set the RentReceiptNFT contract address
     * @param _rentReceiptNFT Address of the RentReceiptNFT contract
     */
    function setRentReceiptNFT(address _rentReceiptNFT) external onlyOwner {
        require(address(rentReceiptNFT) == address(0), "Already set");
        require(_rentReceiptNFT != address(0), "Invalid address");
        rentReceiptNFT = IRentReceiptNFT(_rentReceiptNFT);
    }
    
    /**
     * @notice Create a rental agreement for a property
     * @param _propertyId ID of the property to rent
     */
    function createAgreement(uint256 _propertyId) external nonReentrant returns (uint256) {
        require(
            propertyListing.isPropertyAvailable(_propertyId),
            "Property not available"
        );
        
        (
            ,
            address landlord,
            uint256 rentAmount,
            uint256 securityDeposit,
            uint256 leaseDuration,
            ,
            ,
            ,
        ) = propertyListing.getProperty(_propertyId);
        
        require(msg.sender != landlord, "Landlord cannot rent own property");
        require(propertyToAgreement[_propertyId] == 0 || 
        agreements[propertyToAgreement[_propertyId]].status == AgreementStatus.Completed,
        "Property already has active agreement");
        
        uint256 newAgreementId = agreementCounter++;
        
        agreements[newAgreementId] = Agreement({
            agreementId: newAgreementId,
            propertyId: _propertyId,
            landlord: landlord,
            tenant: msg.sender,
            rentAmount: rentAmount,
            securityDeposit: securityDeposit,
            leaseDuration: leaseDuration,
            leaseStartTime: 0,
            leaseEndTime: 0,
            status: AgreementStatus.Pending,
            totalRentPaid: 0,
            lastPaymentTime: 0,
            depositReturned: false,
            depositReleased: false
        });
        
        propertyToAgreement[_propertyId] = newAgreementId;
        tenantAgreements[msg.sender].push(newAgreementId);
        
        emit AgreementCreated(
            newAgreementId,
            _propertyId,
            msg.sender,
            landlord,
            block.timestamp
        );
        
        return newAgreementId;
    }
    
    /**
     * @notice Deposit rent and security deposit to activate lease
     * @param _agreementId ID of the agreement
     */
    function depositFunds(uint256 _agreementId) external payable nonReentrant {
    Agreement storage agreement = agreements[_agreementId];
    
    require(agreement.tenant != address(0), "Agreement does not exist");
    require(agreement.tenant == msg.sender, "Only tenant can deposit");
    require(agreement.status == AgreementStatus.Pending, "Agreement not pending");
    require(escrowBalance[_agreementId] == 0, "Funds already deposited");


    uint256 required = agreement.rentAmount + agreement.securityDeposit;
    require(msg.value == required, "Incorrect amount sent");

    escrowBalance[_agreementId] = msg.value;

    emit FundsDeposited(_agreementId, msg.sender, agreement.rentAmount, agreement.securityDeposit, block.timestamp);

    _activateLease(_agreementId);
}
    
    /**
     * @dev Internal function to activate lease
     * @param _agreementId ID of the agreement
     */
    function _activateLease(uint256 _agreementId) internal {
        Agreement storage agreement = agreements[_agreementId];
        
        agreement.status = AgreementStatus.Active;
        agreement.leaseStartTime = block.timestamp;
        agreement.leaseEndTime = block.timestamp + agreement.leaseDuration;
        
        // update property status
        propertyListing.updateTenantStatus(agreement.propertyId, true);
        

        _releaseRentToLandlord(_agreementId, agreement.rentAmount);
        
        emit LeaseActivated(
            _agreementId,
            agreement.leaseStartTime,
            agreement.leaseEndTime
        );
    }
    
    /**
     * @dev Internal function to release rent to landlord
     * @param _agreementId ID of the agreement
     * @param _amount Amount to release
     */
    function _releaseRentToLandlord(uint256 _agreementId, uint256 _amount) internal {
    Agreement storage agreement = agreements[_agreementId];
    
    require(escrowBalance[_agreementId] >= _amount, "Insufficient escrow");

    escrowBalance[_agreementId] -= _amount;
    agreement.totalRentPaid += _amount;
    agreement.lastPaymentTime = block.timestamp;

    (bool success, ) = payable(agreement.landlord).call{value: _amount}("");
    require(success, "transfer to landlord failed");

    if (address(rentReceiptNFT) != address(0)) {
        // time based month calculation
        uint256 monthsElapsed = (block.timestamp - agreement.leaseStartTime) / 30 days;
        uint256 leaseMonth = monthsElapsed + 1;

        rentReceiptNFT.mintReceipt(
            agreement.tenant,
            agreement.propertyId,
            _amount,
            leaseMonth
        );
    }

    emit RentPaid(_agreementId, agreement.tenant, _amount, block.timestamp);
    emit RentReleased(_agreementId, agreement.landlord, _amount, block.timestamp);
}
    
    /**
     * @notice Complete lease and return deposit to tenant
     * @param _agreementId ID of the agreement
     */
    function completeLease(uint256 _agreementId) external nonReentrant {
        Agreement storage agreement = agreements[_agreementId];
        
        require(
            msg.sender == agreement.tenant || msg.sender == agreement.landlord,
            "Only tenant or landlord can complete"
        );
        require(agreements[_agreementId].tenant != address(0), "Agreement does not exist");
        require(agreement.status == AgreementStatus.Active, "Agreement not active");
        require(block.timestamp >= agreement.leaseEndTime, "Lease not yet ended");
        require(!agreement.depositReturned, "Deposit already returned");
        
        // Return deposit to tenant
        uint256 depositAmount = agreement.securityDeposit;
        require(escrowBalance[_agreementId] >= depositAmount, "Insufficient balance");
        
        escrowBalance[_agreementId] -= depositAmount;
        agreement.depositReturned = true;
        agreement.status = AgreementStatus.Completed;
        
        (bool success, ) = payable(agreement.tenant).call{value: depositAmount}("");
        require(success, "Deposit return failed");
        
        // Update property status
        propertyListing.updateTenantStatus(agreement.propertyId, false);
        
        emit DepositReturned(_agreementId, agreement.tenant, depositAmount, block.timestamp);
        emit LeaseCompleted(_agreementId, block.timestamp);
    }

/**
 * @notice Pay monthly rent (after lease is active)
 * @param _agreementId ID of the agreement
 */
function payRent(uint256 _agreementId) external payable nonReentrant {
    Agreement storage agreement = agreements[_agreementId];
    
    
    require(agreement.tenant != address(0), "Agreement does not exist");
    require(agreement.tenant == msg.sender, "Only tenant can pay");
    require(agreement.status == AgreementStatus.Active, "Lease not active");
    require(block.timestamp < agreement.leaseEndTime, "Lease already ended");
    require(msg.value == agreement.rentAmount, "Incorrect rent amount");

    escrowBalance[_agreementId] += msg.value;
    
    _releaseRentToLandlord(_agreementId, agreement.rentAmount);
    
    emit RentPaid(_agreementId, msg.sender, msg.value, block.timestamp);
}
    
    /**
     * @notice Release deposit to landlord (in case of damages or breach)
     * @param _agreementId ID of the agreement
     */
    function releaseDepositToLandlord(uint256 _agreementId) external nonReentrant {
        Agreement storage agreement = agreements[_agreementId];
        
        require(agreements[_agreementId].tenant != address(0), "Agreement does not exist");
        require(msg.sender == agreement.landlord, "Only landlord can release");
        require(agreement.status == AgreementStatus.Active, "Agreement not active");
        require(block.timestamp >= agreement.leaseEndTime, "Lease not yet ended");
        require(!agreement.depositReleased, "Deposit already released");
        require(!agreement.depositReturned, "Deposit already returned");
        
        uint256 depositAmount = agreement.securityDeposit;
        require(escrowBalance[_agreementId] >= depositAmount, "Insufficient escrow balance");
        
        escrowBalance[_agreementId] -= depositAmount;
        agreement.depositReleased = true;
        agreement.status = AgreementStatus.Completed;
        
        (bool success, ) = payable(agreement.landlord).call{value: depositAmount}("");
        require(success, "Deposit release failed");
        
        // Update property status
        propertyListing.updateTenantStatus(agreement.propertyId, false);
        
        emit DepositReleasedToLandlord(_agreementId, agreement.landlord, depositAmount, block.timestamp);
        emit LeaseCompleted(_agreementId, block.timestamp);
    }
    
/**
 * @notice Get agreement details
 * @param _agreementId ID of the agreement to query
 * @return agreementId Unique identifier of the rental agreement
 * @return propertyId ID of the associated property
 * @return landlord Address of the property owner or landlord
 * @return tenant Address of the renting tenant
 * @return rentAmount Monthly rent amount in wei
 * @return securityDeposit Security deposit amount in wei
 * @return leaseStartTime Timestamp when the lease began
 * @return leaseEndTime Timestamp when the lease ends
 * @return status Current status of the agreement (enum)
 * @return totalRentPaid Total rent amount paid so far
 */
    function getAgreement(uint256 _agreementId) 
        external 
        view 
        returns (
            uint256 agreementId,
            uint256 propertyId,
            address landlord,
            address tenant,
            uint256 rentAmount,
            uint256 securityDeposit,
            uint256 leaseStartTime,
            uint256 leaseEndTime,
            AgreementStatus status,
            uint256 totalRentPaid
        ) 
    {
        Agreement memory agreement = agreements[_agreementId];
        return (
            agreement.agreementId,
            agreement.propertyId,
            agreement.landlord,
            agreement.tenant,
            agreement.rentAmount,
            agreement.securityDeposit,
            agreement.leaseStartTime,
            agreement.leaseEndTime,
            agreement.status,
            agreement.totalRentPaid
        );
    }
    
    /**
     * @notice Get all agreement IDs for a tenant
     * @param _tenant Address of the tenant
     * @return Array of agreement IDs
     */
    function getTenantAgreements(address _tenant) external view returns (uint256[] memory) {
        return tenantAgreements[_tenant];
    }
    
    /**
     * @notice Get escrow balance for an agreement
     * @param _agreementId ID of the agreement
     * @return uint256 Escrow balance
     */
    function getEscrowBalance(uint256 _agreementId) external view returns (uint256) {
        return escrowBalance[_agreementId];
    }

/**
 * @notice Emergency withdrawal of stuck funds (only owner)
 * @param _agreementId Agreement to withdraw from
 */
function emergencyWithdraw(uint256 _agreementId) external onlyOwner nonReentrant {
    Agreement storage agreement = agreements[_agreementId];

    require(agreement.tenant != address(0), "Agreement does not exist");
    uint256 amount = escrowBalance[_agreementId];
    require(amount > 0, "No funds to withdraw");
    
    require(block.timestamp >= agreement.leaseEndTime, "Lease still active");
    escrowBalance[_agreementId] = 0;
    (bool success, ) = payable(owner()).call{value: amount}("");
    require(success, "Emergency withdrawal failed");
    
    emit EmergencyWithdrawal(_agreementId, amount, block.timestamp);
}
}
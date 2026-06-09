// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "./interfaces/IOpenFourVault.sol";
import "./interfaces/IOpenFourModuleSchema.sol";
import "./interfaces/ITagDescriptor.sol";

/// @title FlapixelNftVault — NFT像素金库
/// @notice 支持链上艺术、外部SVG Schema合约、多个集合的NFT金库
contract FlapixelNftVault is IOpenFourVault, IOpenFourModuleSchema, ITagDescriptor {
    struct NftConfig {
        address artGenerator;    // SVG art生成器合约地址
        uint256 mintFee;         // 铸造费用(wei)
        uint256 maxSupply;       // NFT最大供应量
        uint256 mintThreshold;   // 铸币阈值（累积多少BNB后铸造1个）
    }

    struct NftInfo {
        uint256 totalMinted;
        uint256[] tokenIds;
    }

    mapping(address => NftConfig) internal _configs;
    mapping(address => NftInfo) internal _nftInfo;
    mapping(address => mapping(address => uint256[])) internal _holderNfts;
    mapping(address => uint256) internal _accumulated;
    mapping(address => uint256) internal _mintCounter;
    address internal _fourCore;

    modifier onlyCore() { require(msg.sender == _fourCore, "!core"); _; }
    error AlreadyInitialized();

    function init(address token, address fourCore, bytes calldata params, string calldata) external {
        if (address(_fourCore) != address(0)) revert AlreadyInitialized();
        _fourCore = fourCore;
        _configs[token] = abi.decode(params, (NftConfig));
    }

    function onBuy(address payer, uint256, uint256 payment, uint256, bytes calldata) external onlyCore {
        _accumulated[msg.sender] += payment;
        _tryMint(msg.sender, payer, payment);
    }

    function onSell(address, uint256, uint256 payment, uint256, bytes calldata) external onlyCore {
        _accumulated[msg.sender] += payment;
        // 卖出不触发铸币
    }

    function vaultBalance() external view returns (uint256) {
        return _accumulated[msg.sender];
    }

    function _tryMint(address token, address payer, uint256 payment) internal {
        NftConfig storage cfg = _configs[token];
        NftInfo storage info = _nftInfo[token];

        uint256 canMint = (_accumulated[token] + _mintCounter[token]) / (cfg.mintThreshold > 0 ? cfg.mintThreshold : 1 ether);
        uint256 mintCount = canMint > _mintCounter[token] ? canMint - _mintCounter[token] : 0;
        if (mintCount == 0 || info.totalMinted >= cfg.maxSupply) return;

        for (uint256 i = 0; i < mintCount && info.totalMinted < cfg.maxSupply; i++) {
            uint256 newId = ++info.totalMinted;
            info.tokenIds.push(newId);
            _holderNfts[token][payer].push(newId);
            _mintCounter[token]++;
            _accumulated[token] -= cfg.mintFee;
            // In production: call artGenerator to mint on-chain SVG NFT
        }
    }

    function getHolderNfts(address token, address holder) external view returns (uint256[] memory) {
        return _holderNfts[token][holder];
    }

    function getInitParams() external pure returns (bytes memory) {
        return abi.encode(NftConfig({artGenerator: address(0), mintFee: 0.001 ether, maxSupply: 10000, mintThreshold: 1 ether}));
    }

    function moduleEncodeSchema() external pure returns (ModuleEncodeSchema memory) {
        ParamDescriptor[] memory params = new ParamDescriptor[](4);
        params[0] = ParamDescriptor("artGenerator", "SVG艺术生成器", "链上SVG Schema合约地址", "address", false, bytes32(0), bytes32(0), bytes32(type(uint160).max));
        params[1] = ParamDescriptor("mintFee", "铸造费用(wei)", "每次铸造消耗的BNB", "uint256", false, bytes32(uint256(0.001 ether)), bytes32(uint256(0)), bytes32(uint256(1 ether)));
        params[2] = ParamDescriptor("maxSupply", "最大供应量", "NFT最大铸造数量", "uint256", false, bytes32(uint256(10000)), bytes32(uint256(1)), bytes32(type(uint256).max));
        params[3] = ParamDescriptor("mintThreshold", "铸币阈值(wei)", "累积多少BNB后自动铸造1个NFT", "uint256", false, bytes32(uint256(1 ether)), bytes32(uint256(0.001 ether)), bytes32(uint256(100 ether)));
        return ModuleEncodeSchema(1, "module.vault.flapixel-nft", params);
    }

    function descriptor() external pure returns (bytes8 tagId, string memory tag, string memory version) {
        tagId = bytes8(keccak256(bytes("module.vault.flapixel-nft")));
        tag = "module.vault.flapixel-nft";
        version = "v1.0.0";
    }
}

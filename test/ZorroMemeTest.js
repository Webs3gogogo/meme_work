const {expect} = require('chai');
const {ethers} = require('hardhat');

describe('ZorroMeme Test', () => {

    const marketplaceAddress = '0x3B531DaB8c1b6202B3377BDE0E05e9fdfBBbB411'
    const uniswapV2RouterAddress = '0x7a250d5630B4cF539739dF2C5dAcb4c659F2488D'

    let zorroMeme;
    let owner;
    let user1,user2;
    before(async () => {
        const zorroMemeFactory = await ethers.getContractFactory('ZorroMeme');
        [owner,user1,user2] = await ethers.getSigners();
        zorroMeme = await zorroMemeFactory.deploy(
            marketplaceAddress,
            uniswapV2RouterAddress
        );
        await zorroMeme.waitForDeployment();
        console.log('ZorroMeme deployed to: ', await zorroMeme.getAddress());
        console.log('Owner address: ', await zorroMeme.owner());
    })

    it('Token name should be ZorroMeme', async () => {
        expect(await zorroMeme.name()).to.equal('ZorroMeme');
    });

    it('Should have 18 decimals', async () => {
        expect(await zorroMeme.decimals()).to.equal(18);
    });

    it('Should have correct initial supply', async () => {
        const totalSupply = await zorroMeme.totalSupply();
        const ownerBalance = await zorroMeme.balanceOf(owner);
        expect(totalSupply).to.equal(ownerBalance);
    });

    it(`marketingWallet should be equal to  ${marketplaceAddress}`, async () => {
        expect(await zorroMeme.marketingWallet()).to.equal(marketplaceAddress);
    });

    it('create liquidity pool', async () => {)
        const tx = await zorroMeme.createLiquidityPool(10000000000);
        await tx.wait();
        const pairAddress = await zorroMeme.pair();
    });




    // it("transfer normal", async function() {
    //     const transferAmount = ethers.parseEther("100");
    //     await zorroMeme.transfer(user1.address, transferAmount);
    //
    //     const userBalance = await zorroMeme.balanceOf(user1.address);
    //     expect(userBalance).to.be.lessThan(transferAmount);
    // });



})
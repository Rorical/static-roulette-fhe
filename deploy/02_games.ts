import type { DeployFunction } from "hardhat-deploy/types";

const deployGames: DeployFunction = async ({ deployments, ethers, getNamedAccounts }) => {
  const { deployer } = await getNamedAccounts();
  const chips = await deployments.get("StaticChips");
  const leaderboard = await deployments.get("StaticLeaderboard");
  const args = [chips.address, leaderboard.address];
  const pve = await deployments.deploy("StaticRoulette", { from: deployer, args, log: true });
  const arena = await deployments.deploy("StaticRouletteArena", { from: deployer, args, log: true });

  const pveWriterBefore = (await deployments.read("StaticLeaderboard", "pveWriter")) as string;
  const pvpWriterBefore = (await deployments.read("StaticLeaderboard", "pvpWriter")) as string;
  if (pveWriterBefore === ethers.ZeroAddress && pvpWriterBefore === ethers.ZeroAddress) {
    await deployments.execute(
      "StaticLeaderboard",
      { from: deployer, log: true },
      "configureWriters",
      pve.address,
      arena.address,
    );
  }
  const pveWriter = (await deployments.read("StaticLeaderboard", "pveWriter")) as string;
  const pvpWriter = (await deployments.read("StaticLeaderboard", "pvpWriter")) as string;
  if (
    ethers.getAddress(pveWriter) !== ethers.getAddress(pve.address) ||
    ethers.getAddress(pvpWriter) !== ethers.getAddress(arena.address)
  ) {
    throw new Error("Leaderboard writers differ from the game deployments");
  }
  const house = (await deployments.read("StaticChips", "houseRecipient")) as string;
  if (house === ethers.ZeroAddress) {
    await deployments.execute("StaticChips", { from: deployer, log: true }, "mint", pveWriter, 10_000_000n * 10n ** 6n);
  }
  const fundedHouse = (await deployments.read("StaticChips", "houseRecipient")) as string;
  if (ethers.getAddress(fundedHouse) !== ethers.getAddress(pve.address)) {
    throw new Error("CHIP house recipient differs from the PvE deployment");
  }
};

deployGames.id = "deploy_staticRouletteV2";
deployGames.tags = ["Games", "StaticRoulette", "StaticRouletteArena"];
deployGames.dependencies = ["Economy"];

export default deployGames;

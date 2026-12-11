import type { DeployFunction } from "hardhat-deploy/types";

const deployGames: DeployFunction = async ({ deployments, ethers, getNamedAccounts }) => {
  const { deployer } = await getNamedAccounts();
  const chips = await deployments.get("StaticChips");
  const leaderboard = await deployments.get("StaticLeaderboard");
  const args = [chips.address, leaderboard.address];
  const pve = await deployments.deploy("StaticRoulette", { from: deployer, args, log: true });
  const arena = await deployments.deploy("StaticRouletteArena", { from: deployer, args, log: true });

  const house = (await deployments.read("StaticChips", "houseRecipient")) as string;
  if (house === ethers.ZeroAddress) {
    await deployments.execute(
      "StaticChips",
      { from: deployer, log: true },
      "mint",
      pve.address,
      10_000_000n * 10n ** 6n,
    );
  } else if (ethers.getAddress(house) !== ethers.getAddress(pve.address)) {
    throw new Error("CHIP house recipient differs from the PvE deployment");
  }

  const pveWriter = (await deployments.read("StaticLeaderboard", "pveWriter")) as string;
  const pvpWriter = (await deployments.read("StaticLeaderboard", "pvpWriter")) as string;
  if (pveWriter === ethers.ZeroAddress && pvpWriter === ethers.ZeroAddress) {
    await deployments.execute(
      "StaticLeaderboard",
      { from: deployer, log: true },
      "configureWriters",
      pve.address,
      arena.address,
    );
  } else if (
    ethers.getAddress(pveWriter) !== ethers.getAddress(pve.address) ||
    ethers.getAddress(pvpWriter) !== ethers.getAddress(arena.address)
  ) {
    throw new Error("Leaderboard writers differ from the game deployments");
  }
};

deployGames.id = "deploy_staticRouletteV2";
deployGames.tags = ["Games", "StaticRoulette", "StaticRouletteArena"];
deployGames.dependencies = ["Economy"];

export default deployGames;

import type { DeployFunction } from "hardhat-deploy/types";

const deployAchievements: DeployFunction = async ({ deployments, getNamedAccounts }) => {
  const { deployer } = await getNamedAccounts();
  const leaderboard = await deployments.get("StaticLeaderboard");
  const pve = await deployments.get("StaticRoulette");
  const arena = await deployments.get("StaticRouletteArena");
  await deployments.deploy("StaticAchievements", {
    from: deployer,
    args: [leaderboard.address, pve.address, arena.address],
    log: true,
  });
};

// Use the existing game deployment records. This tag has no deployment dependencies.
deployAchievements.tags = ["Achievements", "StaticAchievements"];

export default deployAchievements;

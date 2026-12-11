import type { DeployFunction } from "hardhat-deploy/types";

const deployEconomy: DeployFunction = async ({ deployments, getNamedAccounts }) => {
  const { deployer } = await getNamedAccounts();
  await deployments.deploy("StaticChips", { from: deployer, log: true });
  await deployments.deploy("StaticLeaderboard", { from: deployer, log: true });
};

deployEconomy.id = "deploy_economy";
deployEconomy.tags = ["Economy"];

export default deployEconomy;

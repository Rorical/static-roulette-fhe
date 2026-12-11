import { DeployFunction } from "hardhat-deploy/types";
import { HardhatRuntimeEnvironment } from "hardhat/types";

const func: DeployFunction = async function (hre: HardhatRuntimeEnvironment) {
  const { deployer } = await hre.getNamedAccounts();
  const { deploy } = hre.deployments;

  await deploy("StaticRoulette", {
    from: deployer,
    log: true,
  });
};
export default func;
func.id = "deploy_staticRoulette"; // id required to prevent reexecution
func.tags = ["StaticRoulette"];

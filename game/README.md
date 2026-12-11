# 异常频段（Static Roulette）

第一人称的磁带轮盘赌：在监听室里和异常实体对坐，靠概率推算和虚张声势活下来。项目处于原型阶段，目前可以在灰盒监听桌上和 bot 打完整的一局，对手是第一个实体「不可名状之物」。

## 运行

需要 [Godot 4.7](https://godotengine.org/download)（标准版，不需要 .NET）。

```sh
godot --path . --import   # 首次运行前生成导入缓存
godot --path .
```

也可以在 Godot 编辑器里导入 `project.godot` 后按 F5。

轮到你时，点击桌上的道具使用它，点击扩音器把当前磁带放给对手听，点击耳机放给自己听。鼠标悬停在物件上会显示名称。

## 测试与平衡性模拟

```sh
godot --headless --path . --script res://tests/run_tests.gd
godot --headless --path . --script res://tools/simulate_duels.gd -- 10000
```

模拟让两个 bot 对打指定局数，输出先手胜率、平均轮数和每种道具的抽取方胜率。相同的参数得到相同的结果。

## 重新生成模型

`models/` 下的模型全部由 `tools/blender/` 里的脚本生成，需要 [Blender 5.1](https://www.blender.org/download/)：

```sh
blender -b --factory-startup --python tools/blender/build_models.py
blender -b --factory-startup --python tools/blender/build_models.py -- cassette room   # 只重建指定模型
```

脚本只给材质上纯色。导入时 `rendering/surface_wear.gd` 会给所有模型统一加上磨损和污渍，这是项目的场景导入默认设置，新加的模型也会自动套用。

脚本里的坐标都按 Godot 的坐标系写（Y 朝上，+Z 朝向玩家）。游戏要驱动的部件（指针、转台、卷盘、盖子）是独立节点，锚点用空节点导出，场景按名字找它们。

## 重新生成占位音效

```sh
godot --headless --path . --script res://tools/bake_placeholder_sounds.gd
```

## 目录

- `rules/`：对局规则，纯逻辑，不依赖节点
- `bots/`：按固定策略出牌的 bot，供模拟使用
- `desk/`：监听桌和桌上的部件，负责显示对局和接收玩家操作
- `entities/`：异常实体，每个实体一个子目录
- `room/`：监听室场景，也是游戏的主场景，对局流程在这里推进
- `rendering/`：全屏后处理
- `tools/`：命令行脚本
- `tests/`：规则测试
- `fonts/`：随项目分发的字体及其许可证
- `models/`：模型，由 `tools/blender/` 生成
- `audio/`：音效。目前全部是合成的占位音，由 `tools/bake_placeholder_sounds.gd` 生成

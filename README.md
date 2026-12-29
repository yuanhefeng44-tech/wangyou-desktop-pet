# 忘忧桌面宠物 Wangyou Desktop Pet

Q版萱草精灵忘忧的 Windows 桌面宠物。PowerShell + WPF，免安装。

## 运行
解压完整素材包后双击 `Start-Wangyou-Pet.bat`。
帧动画素材（anim/ 目录，6状态透明PNG帧）不在本仓库内，需单独下载素材包放入同目录。

## 形象
- 唯一基准：定稿Q版图（2.5头身、尖耳朵、萱草花冠、奶油黄渐变橙发、花粉雀斑、抱纸星星罐）
- 头发垂顺不飘，头身连体，比例/手/头脖子以定稿图为准

## 动画管线（学大肥鱼 dsh-pet）
AI绿幕动作视频 → ffmpeg chromakey抠像 → 透明帧动画（10fps, 300x400）
状态：idle / sleep / stars / surprised / sad / thinking

## 功能
散步、拖拽甩出物理、边缘吸附、按压Q弹、待办、天气、番茄钟、
好感度、语音播报、系统托盘、鼠标穿透、开机自启、配置记忆。

详见 docs/PLAN.md

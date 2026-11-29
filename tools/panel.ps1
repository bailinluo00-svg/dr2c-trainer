# Script-based launcher for the DR2C trainer (self-contained: C# source embedded).
# It compiles the WinForms UI in memory, so no .exe is ever written to disk and
# Windows SmartScreen / Defender never shows the "unrecognized app" prompt.
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# Add-Type cannot embed resources, so point the panel at the loose hack.df.
$env:DR2C_HACKDF = Join-Path (Split-Path -Parent $PSScriptRoot) 'hack\hack.df'

$source = @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Forms;

// DR2C Trainer: one window that can install/remove the mod file and toggle
// cheats by posting Ctrl+<n> to the game window. It never touches memory or
// save files: effects live in the game session only.
public class DR2CTrainer : Form
{
    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool PostMessage(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern uint MapVirtualKey(uint uCode, uint uMapType);

    private delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern bool EnumWindows(EnumProc cb, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern int GetClassName(IntPtr hWnd, StringBuilder s, int n);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetWindowText(IntPtr hWnd, StringBuilder s, int n);

    [DllImport("user32.dll")]
    private static extern bool IsWindowVisible(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);

    private const uint WM_KEYDOWN = 0x0100;
    private const uint WM_KEYUP = 0x0101;
    private const uint WM_CHAR = 0x0102;
    private const int VK_BACK = 0x08;
    private const int VK_CONTROL = 0x11;
    private const int VK_RETURN = 0x0D;

    private const int HK_ALL = 0;
    private const int HK_RES = 1;
    private const int HK_HEAL = 2;
    private const int HK_CAR = 3;
    private const int HK_CONSOLE = 9;

    private const string MOD_DIR = "deathforth\\hack";
    private const string MOD_FILE = "hack.df";

    // Console channel timing, in milliseconds. Everything here is a trade-off
    // between "feels instant" and "the game never drops a character".
    // The game consumes input once per frame (~16 ms). 18 ms per character was
    // too tight: the log showed dropped / replaced characters ("console-clse",
    // "pr1int") and the start of "console-close" being eaten when the previous
    // command was still running ("le-close"), so we type at 26 ms and wait a
    // full 300 ms after the command before typing the closing line.
    private const int HK_HOLD_MS = 10;
    private const int CONSOLE_OPEN_MS = 220;
    // After Ctrl+9 the console is always open, so backspaces are safe. They
    // remove the stray "9" typed when the console was already open, plus any
    // leftovers from an earlier failed run.
    private const int CONSOLE_BS_COUNT = 24;
    private const int CONSOLE_BS_MS = 6;
    private const int CONSOLE_CLEAR_MS = 150;
    private const int CONSOLE_TYPE_MS = 26;
    private const int CONSOLE_ENTER_MS = 40;
    private const int CONSOLE_EXEC_MS = 300;
    private const int CONSOLE_SETTLE_MS = 220;
    private const int MAX_QUEUE = 64;

    // Item table, generated from the game's weapon list (id|中文名|标签).
    // The id is the weapon definition index understood by "<id> cheat-item".
    private static readonly string[] ItemTable = new string[] {
        "0|空手|punch",
        "1|利爪|claw",
        "2|空手道|karate",
        "3|拳击|boxing",
        "4|功夫|kungfu",
        "5|相扑|sumo",
        "6|喷灯|blowtorch",
        "7|链锯|chainsaw",
        "8|棒球棒|baseballbat",
        "9|钉板|nailboard",
        "10|管钳|wrench",
        "11|大锤|sledgehammer",
        "12|厨刀|kitchenknife",
        "13|菜刀|meatcleaver",
        "14|刮勺|spatula",
        "15|手斧|hatchet",
        "16|牛仔步枪|cowboyrifle",
        "17|狩猎步枪|huntingrifle",
        "18|霰弹枪|shotgun",
        "19|连发霰弹枪|autoshotgun",
        "20|独头霰弹枪|slugshotgun",
        "21|敖犬霰弹枪|bigdawg",
        "22|柯二特.45左轮|dolt45",
        "23|手枪|pistol",
        "24|狮鼻左轮|snubnose",
        "25|乌兹冲锋枪|uzi",
        "26|AK47突击步枪|ak47",
        "27|拐杖|cane",
        "28|煎锅|fryingpan",
        "29|阿宅武士刀|otakukatana",
        "30|一片木板|pieceofwood",
        "31|撬棍|crowbar",
        "32|警棍|nightstick",
        "33|板球棒|cricketbat",
        "34|铝合金球棒|aluminumbat",
        "35|大腿骨|femur",
        "36|高尔夫球杆|golfclub",
        "37|中世纪战斧|medievalaxe",
        "38|真武士刀|truekatana",
        "39|骑士剑|knightsword",
        "40|双刃大剑|claymore",
        "41|双手剑|zwei",
        "42|消防斧|fireaxe",
        "43|雨伞|umbrella",
        "44|沙滩伞|beachumbrella",
        "45|冰球棒|hockeystick",
        "46|极限冰球棒|xtremehockeystick",
        "47|骑警冰球棒|mountiehockeystick",
        "48|硬纸壳管|cardboardtube",
        "49|干草叉|pitchfork",
        "50|铁铲|shovel",
        "51|树枝|treebranch",
        "52|金属管|metalpipe",
        "53|生锈砍刀|machete1",
        "54|坚固砍刀|machete2",
        "55|停车计价表|parkingmeter",
        "56|可爱魔杖|lovelywand",
        "57|武装刺剑|rapier",
        "58|玩具锤|toyhammer",
        "59|拳铠|gauntlet",
        "60|Punchquest Gauntlet|",
        "61|拳击手套|boxingglove",
        "62|上勾拳|uppercut",
        "63|流星锤|morningstar",
        "64|长杆|pool1",
        "65|长竿|pool2",
        "66|淑女伞|debutanteumbrella",
        "67|梅森砍刀|masonmachete",
        "68|蓝博匕首|rambeuxknife",
        "69|加特林机枪|minigun",
        "70|嘭嘭手枪|ridiculouspistol",
        "71|炸鱼霰弹枪|vlambeershotgun",
        "72|忍者之刃|nkatana",
        "73|初始木剑|woodsword",
        "74|白刃剑|whitesword",
        "75|大师之剑|hero",
        "76|手榴弹|grenade",
        "77|管状炸弹|pipebomb",
        "78|凛克炸弹|lnkbomb",
        "79|空瓶子|bottle",
        "80|苦无|kunai",
        "81|手里剑|shuriken",
        "82|烟雾弹|smokebomb",
        "83|木制回力镖|woodboom",
        "84|金属回旋镖|metalboom",
        "85|风之手里剑|windstar",
        "86|雷神之锤|mjolnir",
        "87|火焰喷射器|flamethrower",
        "88|燃烧弹|molotov",
        "89|僵尸腿|zombleg",
        "90|脊柱|spine",
        "91|脊柱头槌|spineskull",
        "92|螺纹钢筋|rebar",
        "93|魔鬼之叉|devilfork",
        "94|扫把|broom",
        "95|拖把|mop",
        "96|超级拖把|ultramop",
        "97|钓鱼杆|fishing",
        "98|可笑的钓鱼竿|vlamfishing",
        "99|电吉他|guitar",
        "100|驼鹿鹿角|mooseantlers",
        "101|射线枪|RayGun",
        "102|预制木板|2x4",
        "103|手电筒|flashlight",
        "104|点化|pokin'",
        "105|枫叶光束|ehzerbeam",
        "106|猛爪|fierceclaws",
        "107|梅森链锯|masonsaw",
        "108|杀招|masterkung",
        "109|羊角锤|clawhammer",
        "110|榔头|ballpeen",
        "111|橡胶锤|mallet",
        "112|螺丝刀|screwdriver",
        "113|剪刀|scissors",
        "114|手术刀|scalpel",
        "115|冰锥|icepick",
        "116|针织针|knitting",
        "117|短刀|shiv",
        "118|台球球杆|poolcue",
        "119|手提包|purse",
        "120|拨火棍|firepoker",
        "121|扒胎撬棒|tireiron",
        "122|网球拍|tennis",
        "123|船桨|paddle",
        "124|树干|log",
        "125|大树干|biglog",
        "126|空气喇叭|airhorn",
        "127|镰刀|scythe",
        "128|死神镰刀|reaper",
        "129|手镰|sickle",
        "130|女巫扫帚|witch",
        "131|巫师魔杖|wizstick",
        "132|治疗喷雾|healspray",
        "133|平底锅|megafry",
        "134|巨锤|megamaul",
        "135|弱爪|weakclaw",
        "136|山羊屁股|butt",
        "137|泡沫大手|foamhand",
        "138|球迷喇叭|sportshorn",
        "139|骸骨之锤|skullmace",
        "140|罗马短剑|gladius",
        "141|颅骨炸弹|bombskull",
        "142|战术长矛|modspear",
        "143|球杆刺矛|poolspear",
        "144|长杆靴|stickboot",
        "145|月刃斧|bardiche",
        "146|重型金斧|goldenaxe2",
        "147|黄金斧|goldenaxe1",
        "148|坚固厨刀|scleaver",
        "149|超级相扑|supersumo",
        "150|驳壳枪|red9",
        "151|枪托驳壳枪|modred9",
        "152|滑板|bortboard",
        "153|破坏之剑|guster",
        "154|冷钢大剑|demozwei",
        "155|大木棒|woodclub",
        "156|黄金长矛|goldspear",
        "157|炽热烧火棍|hotpoker",
        "158|科学枪|mazer",
        "159|战术警用灯|tacticop",
        "160|猪屁股|pigbutt",
        "161|宝克球|pukeyball",
        "162|铁镐|",
        "163|淑女树干|logladylog",
        "164|究极树干|ultimalog",
        "165|究极骑士剑|megaknight",
        "166|黄金匕首|goldknife",
        "167|琵琶|lute",
        "168|匕首|dagger",
        "169|战戟|halberd",
        "170|峨眉刺|sai",
        "171|蓝色机器人|bluerobot",
        "172|红色机器人|redrobot",
        "173|尖刺球棒|spikedbat",
        "174|镶钉球棒|megaspikedbat",
        "175|旧靴子|throwingboot",
        "176|黄铜指虎|knucks",
        "177|传火大剑|firelink",
        "178|弑龙者|dragonslayer",
        "179|骑兵军刀|cavalry",
        "180|海盗弯刀|cutlass",
        "181|树枝修剪器|branchtrim",
        "182|洛科手炮|gigaman",
        "183|巨大树干|giantclub",
        "184|绿色炮台|greenturretgun",
        "185|红炮塔|redturretgun",
        "186|红色炮塔|turretred",
        "187|绿色炮塔|turretgreen",
        "188|消音手枪|silentpistol",
        "189|狙击步枪|silentrifle",
        "190|消音霰弹枪|silentshotgun",
        "191|太阳能科学枪|solarmazer",
        "192|海盗大炮|cannon",
        "193|船长大炮|captaincannon",
        "194|科学装置|doodad",
        "195|除草机|whacker",
        "196|吹叶机|blower",
        "197|手工榴弹炮|plasmarifle",
        "198|双管霰弹枪|dshotgun",
        "199|链锯手|chainhand",
        "200|农夫霰弹枪|farmdshotgun",
        "201|弓|bow",
        "202|丘比特之弓|cupidbow",
        "203|骨锯|bonesaw",
        "204|XL喷灯|xlblowtorch",
        "205|电动链锯|echainsaw",
        "206|毁灭链锯|moodysaw",
        "207|火箭炮|bazooka",
        "208|毁灭火箭炮|moodyrocket",
        "209|榴弹发射器|glaunch",
        "210|地雷|landmine",
        "211|旋风脚|karatay",
        "212|弹跳踢|roundhouse",
        "213|波动拳|punchball",
        "214|电动割草机|ewhacker",
        "215|电动吹叶机|eblower",
        "216|铁匠锤|blackhammer",
        "217|凝固汽油枪|napalm",
        "218|钉耙|rake",
        "219|锄头|hoe",
        "220|铁锯|woodsaw",
        "221|勺子|spoon",
        "222|黄油刀|butter",
        "223|餐叉|tfork",
        "224|通灵餐叉|hauntfork",
        "225|通灵黄油刀|hauntknife",
        "226|通灵勺子|hauntspoon",
        "227|魔仙棒|fairybat",
        "228|雪铲|snowshovel",
        "229|鼠咬|ratbite",
        "230|合金切割器|nugspunch",
        "231|求生匕首|survknife",
        "232|黄金手枪|goldpistol",
        "233|黄蜂霰弹枪|lildawg",
        "234|黄金手术刀|goldscalp",
        "235|Jackhammer|jackhammer",
        "236|电动冲击锤|ejhammer",
        "237|噼啪鞭炮|firecrackers",
        "238|Roman candle|romancandle",
        "239|噼啪爆竹|koboomer",
        "240|Mount Dingus|mountdingus",
        "241|动力冲拳|chargepunch",
        "242|动力猛砸|slampunch",
        "243|机械断头台|botpunch",
        "244|自动钉枪|multnail",
        "245|极速模式|multmode",
        "246|鸡蛋|egg",
        "247|突击霰弹枪|assault",
        "248|FireEx|fireex",
        "249|鸡蛋|egg",
    };

    private static Item[] itemList;

    private sealed class Item
    {
        public int Id;
        public string Name;
        public string Tag;
        public override string ToString() { return Name + "    #" + Id; }
    }

    private static Item[] GetItems()
    {
        if (itemList != null) return itemList;
        Item[] arr = new Item[ItemTable.Length];
        for (int i = 0; i < ItemTable.Length; i++)
        {
            string[] p = ItemTable[i].Split('|');
            Item it = new Item();
            it.Id = int.Parse(p[0]);
            it.Name = p[1];
            it.Tag = p.Length > 2 ? p[2] : "";
            arr[i] = it;
        }
        itemList = arr;
        return arr;
    }

    private IntPtr hwnd = IntPtr.Zero;
    private int gamePid;

    private Label lblTitle;
    private Label lblVer;
    private Label lblStatus;
    private Label lblMod;
    private ToolTip tips;
    private CheckBox cbRes;
    private CheckBox cbHeal;
    private CheckBox cbCar;
    private Button btnNoBreak;
    private Button btnNoStam;
    private Button btnOhk;
    private Button btnMorale;
    private Button btnZombo;
    private Button btnChassis;
    private Button btnEngine;
    private Button btnItems;
    private Button btnAll;
    private Button btnStop;
    private Button btnInstall;
    private Button btnUninstall;
    private TextBox txtLog;

    private Control[] gameControls;

    private ItemWindow itemWin;

    private Timer tick;
    private DateTime nextRes = DateTime.MinValue;
    private DateTime nextHeal = DateTime.MinValue;
    private DateTime nextStatus = DateTime.MinValue;

    private bool chassisOn;
    private bool engineOn;
    private bool busy;
    private volatile bool sending;
    private readonly object sendLock = new object();

    private sealed class Job
    {
        public IntPtr Target;
        public string Cmd;
        public string Label;
        public int Hotkey = -1;
    }

    private readonly Queue<Job> jobs = new Queue<Job>();

    public DR2CTrainer()
    {
        Text = "DR2C Trainer v0.1.3";
        ClientSize = new Size(470, 700);
        FormBorderStyle = FormBorderStyle.FixedSingle;
        MaximizeBox = false;
        BackColor = Color.FromArgb(24, 26, 30);
        ForeColor = Color.FromArgb(230, 232, 236);
        Font = new Font("Microsoft YaHei UI", 9f);

        tips = new ToolTip();

        lblTitle = new Label();
        lblTitle.Text = "DEATH ROAD TO CANADA  ·  修改器";
        lblTitle.Font = new Font("Microsoft YaHei UI", 12.5f, FontStyle.Bold);
        lblTitle.ForeColor = Color.FromArgb(255, 196, 92);
        lblTitle.SetBounds(16, 12, 340, 26);

        lblVer = new Label();
        lblVer.Text = "v0.1.3";
        lblVer.TextAlign = ContentAlignment.MiddleRight;
        lblVer.Font = new Font("Microsoft YaHei UI", 8.25f);
        lblVer.ForeColor = Color.FromArgb(132, 136, 150);
        lblVer.SetBounds(366, 18, 88, 18);

        lblStatus = new Label();
        lblStatus.Text = "● 游戏：检测中…";
        lblStatus.SetBounds(16, 44, 250, 18);

        lblMod = new Label();
        lblMod.Text = "● Mod：检测中…";
        lblMod.ForeColor = Color.FromArgb(140, 144, 156);
        lblMod.SetBounds(272, 44, 182, 18);

        Panel accent = new Panel();
        accent.BackColor = Color.FromArgb(64, 68, 80);
        accent.SetBounds(16, 68, 438, 1);

        int y = 78;

        Label cap1 = MakeCaption("常用操作", y);
        y += 22;
        btnAll = MakeButton("一键全开   (Ctrl+0)", 16, y, 288, 40, 1);
        btnStop = MakeButton("全部停止", 312, y, 142, 40, 0);
        y += 48;
        btnItems = MakeButton("刷物品…   共 " + ItemTable.Length + " 件", 16, y, 438, 40, 3);
        y += 48;

        Label cap2 = MakeCaption("自动保持 · 勾选后持续生效", y);
        y += 22;
        cbRes = MakeCheck("无限资源", "食物 / 油 / 医疗 500 · 弹药 300   Ctrl+1", y, 432);
        y += 24;
        cbHeal = MakeCheck("全队回血", "持续保持满血   Ctrl+2", y, 432);
        y += 24;
        cbCar = MakeCheck("载具耐久", "Ctrl+3", y, 210);
        btnChassis = MakeButton("底盘 关", 236, y, 104, 24, 0);
        btnEngine = MakeButton("引擎 关", 346, y, 104, 24, 0);
        y += 32;

        Label cap3 = MakeCaption("战斗强化 · 点一次生效，换武器后需再点", y);
        y += 22;
        btnNoBreak = MakeButton("武器永不损坏", 16, y, 214, 32, 0);
        btnOhk = MakeButton("一击必杀", 240, y, 214, 32, 0);
        y += 36;
        btnNoStam = MakeButton("不耗体力 + 清疲劳", 16, y, 214, 32, 0);
        btnMorale = MakeButton("全体士气拉满", 240, y, 214, 32, 0);
        y += 42;

        Label cap4 = MakeCaption("其他", y);
        y += 22;
        btnZombo = MakeButton("佐博点 +999（会写入存档）", 16, y, 438, 32, 2);
        y += 42;

        Label cap5 = MakeCaption("维护", y);
        y += 22;
        btnInstall = MakeButton("安装 / 更新 Mod", 16, y, 214, 30, 0);
        btnUninstall = MakeButton("卸载 Mod", 240, y, 214, 30, 0);
        y += 40;

        Label cap6 = MakeCaption("运行日志", y);
        y += 22;

        txtLog = new TextBox();
        txtLog.Multiline = true;
        txtLog.ReadOnly = true;
        txtLog.ScrollBars = ScrollBars.Vertical;
        txtLog.BackColor = Color.FromArgb(15, 17, 20);
        txtLog.ForeColor = Color.FromArgb(132, 210, 140);
        txtLog.BorderStyle = BorderStyle.FixedSingle;
        txtLog.Font = new Font("Consolas", 8.25f);
        txtLog.SetBounds(16, y, 438, ClientSize.Height - y - 12);

        Controls.Add(lblTitle);
        Controls.Add(lblVer);
        Controls.Add(accent);
        Controls.Add(lblStatus);
        Controls.Add(lblMod);
        Controls.Add(cap1);
        Controls.Add(cbRes);
        Controls.Add(cbHeal);
        Controls.Add(cbCar);
        Controls.Add(btnChassis);
        Controls.Add(btnEngine);
        Controls.Add(cap2);
        Controls.Add(btnNoBreak);
        Controls.Add(btnOhk);
        Controls.Add(btnNoStam);
        Controls.Add(btnMorale);
        Controls.Add(cap3);
        Controls.Add(btnItems);
        Controls.Add(cap4);
        Controls.Add(btnZombo);
        Controls.Add(cap5);
        Controls.Add(btnAll);
        Controls.Add(btnStop);
        Controls.Add(cap6);
        Controls.Add(btnInstall);
        Controls.Add(btnUninstall);
        Controls.Add(txtLog);

        tips.SetToolTip(cbRes, "每 2 秒自动重发一次，保持后备箱资源充足");
        tips.SetToolTip(cbHeal, "每 0.4 秒自动重发一次，全队持续满血");
        tips.SetToolTip(cbCar, "底盘与引擎两条耐久一起锁满，撞车与行驶磨损都不掉");
        tips.SetToolTip(btnChassis, "只锁底盘耐久，可与引擎分开");
        tips.SetToolTip(btnEngine, "只锁引擎耐久，可与底盘分开");
        tips.SetToolTip(btnNoBreak, "全队当前手持武器不再磨损；换了武器要再点一次");
        tips.SetToolTip(btnOhk, "全队当前手持武器一击必杀；换了武器要再点一次");
        tips.SetToolTip(btnNoStam, "挥武器不消耗体力，同时清除全队的疲劳（TIRED）状态");
        tips.SetToolTip(btnMorale, "把所有队员的士气拉到上限");
        tips.SetToolTip(btnItems, "打开物品列表：选中一件，刷给主控角色");
        tips.SetToolTip(btnAll, "等同 Ctrl+0：开启除佐博点以外的全部效果");
        tips.SetToolTip(btnStop, "取消自动保持的勾选，并关闭载具保护（已生效的效果保留到本次游戏结束）");
        tips.SetToolTip(btnZombo, "会写入 gstats.save（安装时已备份），不进一键全开");
        tips.SetToolTip(btnInstall, "把 hack.df 复制到游戏目录，安装前自动备份存档");
        tips.SetToolTip(btnUninstall, "只删除 deathforth\\hack\\hack.df，游戏立即回到原版");

        gameControls = new Control[] { cbRes, cbHeal, cbCar, btnNoBreak, btnNoStam, btnOhk,
                                       btnMorale, btnZombo, btnChassis, btnEngine, btnItems,
                                       btnAll, btnStop };

        cbRes.CheckedChanged += OnResChanged;
        cbHeal.CheckedChanged += OnHealChanged;
        cbCar.CheckedChanged += OnCarChanged;
        btnNoBreak.Click += OnNoBreakClick;
        btnNoStam.Click += OnNoStamClick;
        btnOhk.Click += OnOhkClick;
        btnMorale.Click += OnMoraleClick;
        btnZombo.Click += OnZomboClick;
        btnChassis.Click += OnChassisClick;
        btnEngine.Click += OnEngineClick;
        btnItems.Click += OnItemsClick;
        btnAll.Click += OnAll;
        btnStop.Click += OnStop;
        btnInstall.Click += OnInstallClick;
        btnUninstall.Click += OnUninstallClick;
        FormClosing += OnClosing;

        tick = new Timer();
        tick.Interval = 100;
        tick.Tick += OnTick;
        tick.Start();

        System.Threading.Thread worker = new System.Threading.Thread(ConsoleWorker);
        worker.IsBackground = true;
        worker.Start();

        Log("就绪。等待游戏窗口 DR2C …");
    }

    // ---------------- small ui helpers ----------------

    private Label MakeCaption(string text, int y)
    {
        Label l = new Label();
        l.Text = text;
        l.Font = new Font("Microsoft YaHei UI", 8.25f, FontStyle.Bold);
        l.ForeColor = Color.FromArgb(120, 150, 190);
        l.SetBounds(14, y, 432, 18);
        return l;
    }

    private CheckBox MakeCheck(string text, string hint, int y, int w)
    {
        CheckBox cb = new CheckBox();
        cb.Text = text + "      " + hint;
        cb.ForeColor = Color.FromArgb(222, 226, 232);
        cb.FlatStyle = FlatStyle.Flat;
        cb.Cursor = Cursors.Hand;
        cb.SetBounds(18, y, w, 24);
        return cb;
    }

    // kind: 0 = normal, 1 = primary (green), 2 = warning (amber), 3 = action (blue)
    private static Button MakeButton(string text, int x, int y, int w, int h, int kind)
    {
        Button b = new Button();
        b.Text = text;
        b.SetBounds(x, y, w, h);
        b.FlatStyle = FlatStyle.Flat;
        b.Cursor = Cursors.Hand;
        b.UseVisualStyleBackColor = false;
        if (kind == 1)
        {
            b.BackColor = Color.FromArgb(74, 92, 62);
            b.ForeColor = Color.FromArgb(214, 240, 190);
            b.FlatAppearance.BorderColor = Color.FromArgb(120, 150, 96);
            b.FlatAppearance.MouseOverBackColor = Color.FromArgb(90, 112, 74);
        }
        else if (kind == 2)
        {
            b.BackColor = Color.FromArgb(92, 72, 46);
            b.ForeColor = Color.FromArgb(255, 226, 180);
            b.FlatAppearance.BorderColor = Color.FromArgb(148, 112, 66);
            b.FlatAppearance.MouseOverBackColor = Color.FromArgb(116, 90, 56);
        }
        else if (kind == 3)
        {
            b.BackColor = Color.FromArgb(44, 66, 92);
            b.ForeColor = Color.FromArgb(202, 226, 255);
            b.FlatAppearance.BorderColor = Color.FromArgb(84, 124, 168);
            b.FlatAppearance.MouseOverBackColor = Color.FromArgb(56, 84, 116);
        }
        else
        {
            b.BackColor = Color.FromArgb(44, 47, 56);
            b.ForeColor = Color.FromArgb(232, 234, 240);
            b.FlatAppearance.BorderColor = Color.FromArgb(84, 88, 104);
            b.FlatAppearance.MouseOverBackColor = Color.FromArgb(58, 62, 74);
        }
        return b;
    }

    private void Log(string s)
    {
        txtLog.AppendText(DateTime.Now.ToString("HH:mm:ss") + "  " + s + Environment.NewLine);
        txtLog.SelectionStart = txtLog.TextLength;
        txtLog.ScrollToCaret();
    }

    private void LogSafe(string s)
    {
        try
        {
            if (txtLog.IsDisposed) return;
            if (txtLog.InvokeRequired) txtLog.BeginInvoke(new Action<string>(Log), s);
            else Log(s);
        }
        catch { }
    }

    // ---------------- game window ----------------

    private bool Attach()
    {
        hwnd = IntPtr.Zero;
        gamePid = 0;
        try { EnumWindows(FindGameWindow, IntPtr.Zero); }
        catch { }
        return hwnd != IntPtr.Zero;
    }

    private bool FindGameWindow(IntPtr h, IntPtr lParam)
    {
        if (!IsWindowVisible(h)) return true;

        // 先用窗口类名做廉价预筛，避免对每个窗口都去查进程
        StringBuilder cls = new StringBuilder(128);
        GetClassName(h, cls, 128);
        if (cls.ToString() != "SDL_app") return true;

        StringBuilder title = new StringBuilder(128);
        GetWindowText(h, title, 128);

        uint pid;
        GetWindowThreadProcessId(h, out pid);
        if (pid == 0) return true;

        string proc = "";
        try { proc = System.Diagnostics.Process.GetProcessById((int)pid).ProcessName; } catch { }

        // 进程名或窗口标题任一命中即可，避免本地化标题导致连不上
        bool procMatch = proc.Equals("DR2C", StringComparison.OrdinalIgnoreCase)
                      || proc.Equals("DeathRoadToCanada", StringComparison.OrdinalIgnoreCase);
        bool titleMatch = title.ToString().IndexOf("DR2C", StringComparison.OrdinalIgnoreCase) >= 0;
        if (!procMatch && !titleMatch) return true;

        hwnd = h;
        gamePid = (int)pid;
        return false;
    }

    private bool PostKeyTo(IntPtr target, int vk, bool up)
    {
        uint scan = MapVirtualKey((uint)vk, 0);
        long lp = 1 | ((long)scan << 16);
        if (up) lp |= 0xC0000000L;
        uint msg = up ? WM_KEYUP : WM_KEYDOWN;
        return PostMessage(target, msg, (IntPtr)vk, new IntPtr(lp));
    }

    // 完整按键序列：按下/松开 Ctrl 与数字键。
    private bool SendHotkeyTo(IntPtr target, int number)
    {
        if (target == IntPtr.Zero) return false;
        int vk = 0x30 + number;
        PostKeyTo(target, VK_CONTROL, false);
        System.Threading.Thread.Sleep(HK_HOLD_MS);
        bool ok = PostKeyTo(target, vk, false);
        System.Threading.Thread.Sleep(HK_HOLD_MS);
        PostKeyTo(target, vk, true);
        System.Threading.Thread.Sleep(HK_HOLD_MS);
        PostKeyTo(target, VK_CONTROL, true);
        return ok;
    }

    // 周期性重发放到后台线程，避免每次发送都阻塞 UI 线程。
    private void SendPeriodic(int number)
    {
        if (sending) return;
        IntPtr target = hwnd;
        if (target == IntPtr.Zero) return;
        sending = true;
        System.Threading.ThreadPool.QueueUserWorkItem(delegate
        {
            try
            {
                lock (sendLock) { SendHotkeyTo(target, number); }
            }
            finally { sending = false; }
        });
    }

    // 热键也走同一条队列：之前在 UI 线程上直接抢 sendLock，控制台任务运行
    // 期间窗口会卡住，期间的连点被 Windows 合并掉，看起来就是“点了没反应”。
    private void SendNow(int number, string label)
    {
        if (!Attach())
        {
            Log("游戏未运行，忽略：" + label);
            return;
        }
        Job job = new Job();
        job.Target = hwnd;
        job.Hotkey = number;
        job.Label = label;
        Enqueue(job);
    }

    // ---------------- console channel for panel-only buttons ----------------
    // Functions without a hotkey run through the game's own console (Ctrl+9,
    // PANTEST4). The command and "console-close" are typed as two separate
    // lines: if the command errors out (wrong mod version, typo) the console
    // stays open and the interpreter drops the rest of the line, so a second
    // line is the only reliable way to always close it.
    // Success is judged from the game log (%APPDATA%\.madgarden\DR2C\
    // dr2c_log_*.txt): an interpreter error is written there as "ERROR: ...".

    private void PostChar(IntPtr target, int code)
    {
        PostMessage(target, WM_CHAR, (IntPtr)code, IntPtr.Zero);
    }

    private void PressEnter(IntPtr target)
    {
        PostKeyTo(target, VK_RETURN, false);
        System.Threading.Thread.Sleep(25);
        PostKeyTo(target, VK_RETURN, true);
        System.Threading.Thread.Sleep(CONSOLE_ENTER_MS);
        PostChar(target, VK_RETURN);
    }

    private void RunConsole(string cmd, string label)
    {
        if (!Attach())
        {
            Log("游戏未运行，忽略：" + label);
            return;
        }
        Job job = new Job();
        job.Target = hwnd;
        job.Cmd = cmd;
        job.Label = label;
        Enqueue(job);
    }

    // 队列不再丢弃：忙的时候照常入队并告诉用户排在第几条。只有队列满
    // （连点几十次）才拒绝，而且拒绝也会写进日志。
    private void Enqueue(Job job)
    {
        int ahead;
        lock (jobs)
        {
            if (jobs.Count >= MAX_QUEUE)
            {
                Log("队列已满（" + jobs.Count + " 条待发），已拒绝：" + job.Label + "，请稍后再点。");
                return;
            }
            jobs.Enqueue(job);
            ahead = jobs.Count - 1;
        }
        if (ahead > 0)
            Log("已排队：" + job.Label + "（队列中还有 " + ahead + " 条）");
    }

    private void ConsoleWorker()
    {
        while (true)
        {
            Job job = null;
            lock (jobs)
            {
                if (jobs.Count > 0) job = jobs.Dequeue();
            }
            if (job == null)
            {
                System.Threading.Thread.Sleep(30);
                continue;
            }

            // 一直等到发送通道空闲：控制台任务偶尔要 2 秒，等待比跳过安全。
            System.Threading.Monitor.Enter(sendLock);
            try
            {
                if (job.Hotkey >= 0)
                {
                    if (SendHotkeyTo(job.Target, job.Hotkey))
                        LogSafe("已发送 " + job.Label + " (Ctrl+" + job.Hotkey + ")");
                    else
                        LogSafe("发送失败：" + job.Label + "（请右键以管理员身份运行）");
                }
                else
                {
                    ExecuteConsole(job);
                }
            }
            catch (Exception ex)
            {
                LogSafe("执行失败：" + job.Label + "：" + ex.Message);
            }
            finally
            {
                System.Threading.Monitor.Exit(sendLock);
            }
        }
    }

    private void ExecuteConsole(Job job)
    {
        IntPtr target = job.Target;
        string logFile = NewestGameLog();
        long logOffset = logFile == null ? 0 : FileLength(logFile);

        // Ctrl+9 只负责“打开”控制台：控制台已经开着时它只会把 "9" 打进
        // 输入行，命令于是变成 "9cheat-xxx" 报错。按下热键后控制台一定是
        // 打开的，所以这时发退格是安全的——既清掉可能混入的 "9"，也清掉
        // 上一次失败留下的残留（日志里出现过 "122222229cheat-nobreak"）。
        SendHotkeyTo(target, HK_CONSOLE);
        System.Threading.Thread.Sleep(CONSOLE_OPEN_MS);
        ClearLine(target);
        // 清行后停一拍：紧跟着发第一个字符会把行首字符吃掉
        // （实测 "cheat-morale" 变成 "heat-morale"）。
        System.Threading.Thread.Sleep(CONSOLE_CLEAR_MS);

        TypeLine(target, job.Cmd);
        PressEnter(target);
        System.Threading.Thread.Sleep(CONSOLE_EXEC_MS);

        // 第二条命令独立成行：上一条即使报错（例如 Mod 版本过旧），
        // 这句也一定会执行，控制台不会残留在屏幕上。
        TypeLine(target, "console-close");
        PressEnter(target);
        System.Threading.Thread.Sleep(CONSOLE_SETTLE_MS);

        ReportResult(job, logFile, logOffset);
    }

    // 用 VK_BACK 清行：之前用的 WM_CHAR 8 实测对控制台无效。
    private void ClearLine(IntPtr target)
    {
        for (int i = 0; i < CONSOLE_BS_COUNT; i++)
        {
            PostKeyTo(target, VK_BACK, false);
            PostKeyTo(target, VK_BACK, true);
            PostChar(target, 8);
            System.Threading.Thread.Sleep(CONSOLE_BS_MS);
        }
    }

    // 游戏把解释器报错写进 dr2c_log_*.txt（"ERROR: not found ..."），
    // 执行前后各取一次文件长度，只比对本次新增的内容。
    private static string NewestGameLog()
    {
        try
        {
            string dir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
                ".madgarden\\DR2C");
            if (!Directory.Exists(dir)) return null;
            string best = null;
            DateTime bestTime = DateTime.MinValue;
            string[] files = Directory.GetFiles(dir, "dr2c_log_*.txt");
            for (int i = 0; i < files.Length; i++)
            {
                DateTime t = File.GetLastWriteTime(files[i]);
                if (t > bestTime) { bestTime = t; best = files[i]; }
            }
            return best;
        }
        catch { return null; }
    }

    private static long FileLength(string file)
    {
        try
        {
            FileInfo fi = new FileInfo(file);
            return fi.Exists ? fi.Length : 0;
        }
        catch { return 0; }
    }

    private static string ReadLogFrom(string file, long offset)
    {
        try
        {
            using (FileStream fs = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                if (offset > fs.Length) offset = 0;
                fs.Seek(offset, SeekOrigin.Begin);
                byte[] buf = new byte[fs.Length - offset];
                int n = fs.Read(buf, 0, buf.Length);
                return Encoding.UTF8.GetString(buf, 0, n);
            }
        }
        catch { return null; }
    }

    private static string FindGameError(string text)
    {
        if (string.IsNullOrEmpty(text)) return null;
        string[] lines = text.Replace("\r", "").Split('\n');
        for (int i = 0; i < lines.Length; i++)
        {
            string s = lines[i].Trim();
            // 日志里每条报错前会带一个 0xF3 之类的坏字节，UTF-8 解码成
            // U+FFFD；不能直接用 StartsWith("ERROR") 判断。
            int idx = s.IndexOf("ERROR", StringComparison.OrdinalIgnoreCase);
            if (idx < 0 || idx > 6) continue;
            s = s.Substring(idx).Trim();
            return s.Length > 220 ? s.Substring(0, 220) + "…" : s;
        }
        return null;
    }

    private void ReportResult(Job job, string logFile, long logOffset)
    {
        string current = NewestGameLog();
        if (current == null)
        {
            LogSafe("已发送：" + job.Label + "（读不到游戏日志，未校验结果）");
            return;
        }

        // 没看到报错时多看两次，避开日志落盘的延迟；否则就会重新出现
        // “游戏明明报错了，面板还写已执行”。
        string err = null;
        for (int attempt = 0; attempt < 3 && err == null; attempt++)
        {
            if (attempt > 0) System.Threading.Thread.Sleep(120);
            current = NewestGameLog();
            if (current == null) break;
            string text = string.Equals(current, logFile, StringComparison.OrdinalIgnoreCase)
                ? ReadLogFrom(current, logOffset)
                : ReadLogFrom(current, 0);
            err = FindGameError(text);
        }

        if (err != null)
            LogSafe("失败：" + job.Label + " — 游戏报错：" + err);
        else
            LogSafe("已执行：" + job.Label + "（游戏无报错）");
    }

    private void TypeLine(IntPtr target, string text)
    {
        for (int i = 0; i < text.Length; i++)
        {
            PostChar(target, text[i]);
            System.Threading.Thread.Sleep(CONSOLE_TYPE_MS);
        }
    }

    // ---------------- item spawner ----------------

    private void SpawnItem(int id, string name)
    {
        string game = FindGameDir();
        if (!ModFileHas(game, "cheat-item"))
        {
            Log("刷物品不可用：游戏里的 Mod 未安装或版本过旧，请先点「安装 / 更新 Mod」并重进游戏。");
            UpdateModLabel();
            return;
        }
        RunConsole(id + " cheat-item", "刷物品：" + name + " (#" + id + ")");
    }

    private void OnItemsClick(object sender, EventArgs e)
    {
        if (itemWin == null || itemWin.IsDisposed)
            itemWin = new ItemWindow(this, GetItems());
        itemWin.Show(this);
        itemWin.BringToFront();
    }

    // ---------------- item picker window ----------------

    private sealed class ItemWindow : Form
    {
        private readonly DR2CTrainer ownerForm;
        private readonly Item[] all;
        private readonly TextBox search;
        private readonly ListBox list;
        private readonly Label count;
        private readonly Label selected;
        private readonly Label last;
        private readonly Button spawn;

        public ItemWindow(DR2CTrainer owner, Item[] items)
        {
            ownerForm = owner;
            all = items;

            Text = "刷物品";
            ClientSize = new Size(420, 568);
            FormBorderStyle = FormBorderStyle.FixedSingle;
            MaximizeBox = false;
            MinimizeBox = false;
            ShowInTaskbar = false;
            StartPosition = FormStartPosition.CenterParent;
            BackColor = Color.FromArgb(24, 26, 30);
            ForeColor = Color.FromArgb(230, 232, 236);
            Font = new Font("Microsoft YaHei UI", 9f);

            Label cap = new Label();
            cap.Text = "搜索：中文名 / 英文标签 / 编号";
            cap.ForeColor = Color.FromArgb(120, 150, 190);
            cap.Font = new Font("Microsoft YaHei UI", 8.25f, FontStyle.Bold);
            cap.SetBounds(14, 10, 392, 18);

            search = new TextBox();
            search.SetBounds(14, 30, 392, 24);
            search.BackColor = Color.FromArgb(15, 17, 20);
            search.ForeColor = Color.FromArgb(230, 232, 236);
            search.BorderStyle = BorderStyle.FixedSingle;

            list = new ListBox();
            list.SetBounds(14, 62, 392, 376);
            list.BackColor = Color.FromArgb(15, 17, 20);
            list.ForeColor = Color.FromArgb(222, 226, 232);
            list.BorderStyle = BorderStyle.FixedSingle;
            list.IntegralHeight = false;
            list.Font = new Font("Microsoft YaHei UI", 9f);

            count = new Label();
            count.SetBounds(14, 444, 120, 18);
            count.ForeColor = Color.FromArgb(140, 144, 156);

            selected = new Label();
            selected.TextAlign = ContentAlignment.MiddleRight;
            selected.SetBounds(140, 444, 266, 18);
            selected.ForeColor = Color.FromArgb(190, 200, 214);

            spawn = MakeButton("刷到主控角色", 14, 468, 250, 36, 1);
            spawn.Enabled = false;
            Button close = MakeButton("关闭", 274, 468, 132, 36, 0);

            last = new Label();
            last.Text = "最近：—";
            last.SetBounds(14, 512, 392, 18);
            last.ForeColor = Color.FromArgb(140, 144, 156);

            Label hint = new Label();
            hint.Text = "任务中生成在脚下 · 道路上放进空武器槽";
            hint.ForeColor = Color.FromArgb(132, 136, 150);
            hint.Font = new Font("Microsoft YaHei UI", 8.25f);
            hint.SetBounds(14, 534, 392, 18);

            Controls.Add(cap);
            Controls.Add(search);
            Controls.Add(list);
            Controls.Add(count);
            Controls.Add(selected);
            Controls.Add(spawn);
            Controls.Add(close);
            Controls.Add(last);
            Controls.Add(hint);

            search.TextChanged += delegate { RefreshList(); };
            list.SelectedIndexChanged += delegate { UpdateSelection(); };
            list.MouseDoubleClick += delegate { SpawnSelected(); };
            list.KeyDown += delegate(object s, KeyEventArgs ev)
            {
                if (ev.KeyCode != Keys.Enter) return;
                SpawnSelected();
                ev.Handled = true;
            };
            spawn.Click += delegate { SpawnSelected(); };
            close.Click += delegate { Close(); };

            RefreshList();
        }

        protected override void OnShown(EventArgs e)
        {
            base.OnShown(e);
            search.Focus();
        }

        private void UpdateSelection()
        {
            Item it = list.SelectedItem as Item;
            selected.Text = it == null ? "已选：—" : "已选：" + it.Name + "  #" + it.Id;
            spawn.Enabled = it != null;
        }

        private void SpawnSelected()
        {
            Item it = list.SelectedItem as Item;
            if (it == null) return;
            ownerForm.SpawnItem(it.Id, it.Name);
            last.ForeColor = Color.FromArgb(132, 210, 140);
            last.Text = "已刷取：" + it.Name + "  #" + it.Id;
        }

        private void RefreshList()
        {
            string q = search.Text.Trim();
            list.BeginUpdate();
            list.Items.Clear();
            int n = 0;
            for (int i = 0; i < all.Length; i++)
            {
                Item it = all[i];
                bool hit = q.Length == 0
                    || it.Name.IndexOf(q, StringComparison.OrdinalIgnoreCase) >= 0
                    || it.Tag.IndexOf(q, StringComparison.OrdinalIgnoreCase) >= 0
                    || it.Id.ToString() == q;
                if (!hit) continue;
                list.Items.Add(it);
                n++;
            }
            list.EndUpdate();
            count.Text = "共 " + n + " 件";
            UpdateSelection();
        }
    }

    // ---------------- mod install / remove ----------------

    private static string FindGameDir()
    {
        string[] candidates = new string[]
        {
            "D:\\Program Files (x86)\\Steam\\steamapps\\common\\DeathRoadToCanada",
            "C:\\Program Files (x86)\\Steam\\steamapps\\common\\DeathRoadToCanada",
            "C:\\Program Files\\Steam\\steamapps\\common\\DeathRoadToCanada",
            "E:\\SteamLibrary\\steamapps\\common\\DeathRoadToCanada",
            "D:\\SteamLibrary\\steamapps\\common\\DeathRoadToCanada"
        };
        for (int i = 0; i < candidates.Length; i++)
        {
            if (File.Exists(Path.Combine(candidates[i], "deathforth\\boot.df"))) return candidates[i];
        }

        try
        {
            Microsoft.Win32.RegistryKey k = Microsoft.Win32.Registry.CurrentUser.OpenSubKey("Software\\Valve\\Steam");
            if (k != null)
            {
                object v = k.GetValue("SteamPath");
                if (v != null)
                {
                    string p = Path.Combine(v.ToString(), "steamapps\\common\\DeathRoadToCanada");
                    if (File.Exists(Path.Combine(p, "deathforth\\boot.df"))) return p;
                }
            }
        }
        catch { }
        return null;
    }

    private static byte[] LoadModBytes()
    {
        string env = Environment.GetEnvironmentVariable("DR2C_HACKDF");
        if (!string.IsNullOrEmpty(env) && File.Exists(env)) return File.ReadAllBytes(env);

        try
        {
            Assembly asm = Assembly.GetExecutingAssembly();
            Stream st = asm.GetManifestResourceStream("hack.df");
            if (st != null)
            {
                byte[] buf = new byte[st.Length];
                st.Read(buf, 0, buf.Length);
                st.Close();
                if (buf.Length > 3) return buf;
            }
        }
        catch { }

        string local = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "hack\\hack.df");
        if (File.Exists(local)) return File.ReadAllBytes(local);

        return null;
    }

    // 安装目录里的 hack.df 是否包含某项功能：用来识别旧的 0.1.2 Mod，
    // 避免面板发出游戏不认识的命令（会报错并把控制台留在屏幕上）。
    private static bool ModFileHas(string game, string token)
    {
        if (game == null) return false;
        try
        {
            string f = Path.Combine(Path.Combine(game, MOD_DIR), MOD_FILE);
            if (!File.Exists(f)) return false;
            return File.ReadAllText(f).IndexOf(token, StringComparison.Ordinal) >= 0;
        }
        catch { return false; }
    }

    private static string ModStateText(string game)
    {
        if (game == null) return "● Mod：找不到游戏目录";
        string f = Path.Combine(Path.Combine(game, MOD_DIR), MOD_FILE);
        if (!File.Exists(f)) return "● Mod：未安装";
        if (!ModFileHas(game, "cheat-item")) return "● Mod：版本过旧，请更新";
        return "● Mod：已安装";
    }

    private void UpdateModLabel()
    {
        string game = FindGameDir();
        lblMod.Text = ModStateText(game);
        lblMod.ForeColor = ModFileHas(game, "cheat-item")
            ? Color.FromArgb(140, 144, 156)
            : Color.FromArgb(230, 180, 110);
    }

    private void OnInstallClick(object sender, EventArgs e)
    {
        string msg = InstallMod();
        Log(msg);
        UpdateModLabel();
    }

    private void OnUninstallClick(object sender, EventArgs e)
    {
        string msg = UninstallMod();
        Log(msg);
        UpdateModLabel();
    }

    private static string InstallMod()
    {
        try
        {
            string game = FindGameDir();
            if (game == null) return "安装失败：找不到游戏目录";
            byte[] data = LoadModBytes();
            if (data == null) return "安装失败：读不到内嵌的 hack.df";

            // 游戏解析器会把 UTF-8 BOM 当成未知词，写入前统一去掉
            if (data.Length >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF)
            {
                byte[] trimmed = new byte[data.Length - 3];
                Array.Copy(data, 3, trimmed, 0, trimmed.Length);
                data = trimmed;
            }

            string dir = Path.Combine(game, MOD_DIR);
            Directory.CreateDirectory(dir);
            string target = Path.Combine(dir, MOD_FILE);
            File.WriteAllBytes(target, data);

            if (!File.Exists(target)) return "安装失败：写入后文件不存在";
            return "已安装：" + target + "（" + data.Length + " 字节，重进游戏后生效）";
        }
        catch (Exception ex) { return "安装失败：" + ex.Message; }
    }

    private static string UninstallMod()
    {
        try
        {
            string game = FindGameDir();
            if (game == null) return "卸载失败：找不到游戏目录";
            string dir = Path.Combine(game, MOD_DIR);
            string file = Path.Combine(dir, MOD_FILE);
            if (File.Exists(file)) File.Delete(file);
            // 只有在目录已空时才删除目录，避免误删用户的其他 mod
            if (Directory.Exists(dir) && Directory.GetFileSystemEntries(dir).Length == 0)
                Directory.Delete(dir, false);
            return "已卸载，游戏恢复原版。";
        }
        catch (Exception ex) { return "卸载失败：" + ex.Message; }
    }

    // ---------------- toggles ----------------

    private void OnResChanged(object sender, EventArgs e)
    {
        if (busy) return;
        if (cbRes.Checked) { SendNow(HK_RES, "无限资源"); nextRes = DateTime.Now.AddSeconds(2); }
        else Log("已停止：无限资源");
    }

    private void OnHealChanged(object sender, EventArgs e)
    {
        if (busy) return;
        if (cbHeal.Checked) { SendNow(HK_HEAL, "不死/回血"); nextHeal = DateTime.Now.AddMilliseconds(400); }
        else Log("已停止：不死/回血");
    }

    private void OnCarChanged(object sender, EventArgs e)
    {
        if (busy) return;
        if (cbCar.Checked)
        {
            SendNow(HK_CAR, "载具耐久（底盘+引擎）");
            chassisOn = true;
            engineOn = true;
            UpdateToggleLabels();
        }
        else
        {
            RunConsole("cheat-car-off", "载具耐久 关");
            chassisOn = false;
            engineOn = false;
            UpdateToggleLabels();
        }
    }

    private void OnNoBreakClick(object sender, EventArgs e) { RunConsole("cheat-nobreak", "武器永不损坏"); }
    private void OnNoStamClick(object sender, EventArgs e) { RunConsole("cheat-nostam", "不耗体力 + 清疲劳"); }
    private void OnOhkClick(object sender, EventArgs e) { RunConsole("cheat-ohk", "一击必杀"); }
    private void OnMoraleClick(object sender, EventArgs e) { RunConsole("cheat-morale", "全体士气拉满"); }
    private void OnZomboClick(object sender, EventArgs e) { RunConsole("cheat-zombo", "佐博点 +999"); }

    private void OnChassisClick(object sender, EventArgs e)
    {
        chassisOn = !chassisOn;
        RunConsole("cheat-chassis", chassisOn ? "底盘 开" : "底盘 关");
        UpdateToggleLabels();
    }

    private void OnEngineClick(object sender, EventArgs e)
    {
        engineOn = !engineOn;
        RunConsole("cheat-engine", engineOn ? "引擎 开" : "引擎 关");
        UpdateToggleLabels();
    }

    private void UpdateToggleLabels()
    {
        ApplyChip(btnChassis, chassisOn, "底盘");
        ApplyChip(btnEngine, engineOn, "引擎");
        busy = true;
        cbCar.Checked = chassisOn && engineOn;
        busy = false;
    }

    private static void ApplyChip(Button b, bool on, string label)
    {
        b.Text = label + (on ? " 开" : " 关");
        b.BackColor = on ? Color.FromArgb(74, 92, 62) : Color.FromArgb(44, 47, 56);
        b.ForeColor = on ? Color.FromArgb(214, 240, 190) : Color.FromArgb(232, 234, 240);
        b.FlatAppearance.BorderColor = on ? Color.FromArgb(120, 150, 96) : Color.FromArgb(84, 88, 104);
        b.FlatAppearance.MouseOverBackColor = on ? Color.FromArgb(90, 112, 74) : Color.FromArgb(58, 62, 74);
    }

    private void OnAll(object sender, EventArgs e)
    {
        busy = true;
        cbRes.Checked = true;
        cbHeal.Checked = true;
        cbCar.Checked = true;
        chassisOn = true;
        engineOn = true;
        UpdateToggleLabels();
        busy = false;
        SendNow(HK_ALL, "一键全开");
        Log("一键全开已入队（不含佐博点）。");
    }

    private void OnStop(object sender, EventArgs e)
    {
        busy = true;
        bool carWasOn = cbCar.Checked || chassisOn || engineOn;
        cbRes.Checked = false;
        cbHeal.Checked = false;
        cbCar.Checked = false;
        chassisOn = false;
        engineOn = false;
        UpdateToggleLabels();
        busy = false;
        if (carWasOn) RunConsole("cheat-car-off", "载具耐久 关");
        Log("已全部停止（已生效的效果保留到本次游戏结束）。");
    }

    private void OnTick(object sender, EventArgs e)
    {
        if (DateTime.Now >= nextStatus)
        {
            nextStatus = DateTime.Now.AddSeconds(1);
            bool ok = Attach();
            lblStatus.Text = ok
                ? "● 游戏：已连接  (PID " + gamePid + ")"
                : "● 游戏：未运行（请先启动游戏）";
            lblStatus.ForeColor = ok ? Color.FromArgb(120, 210, 130) : Color.FromArgb(220, 120, 120);

            lblMod.Text = ModStateText(FindGameDir());
            lblMod.ForeColor = ModFileHas(FindGameDir(), "cheat-item")
                ? Color.FromArgb(140, 144, 156)
                : Color.FromArgb(230, 180, 110);

            for (int i = 0; i < gameControls.Length; i++)
            {
                if (gameControls[i].Enabled != ok) gameControls[i].Enabled = ok;
            }
        }

        DateTime now = DateTime.Now;
        if (cbRes.Checked && now >= nextRes) { nextRes = now.AddSeconds(2); SendPeriodic(HK_RES); }
        if (cbHeal.Checked && now >= nextHeal) { nextHeal = now.AddMilliseconds(400); SendPeriodic(HK_HEAL); }
    }

    private void OnClosing(object sender, FormClosingEventArgs e)
    {
        tick.Stop();
    }

    // ---------------- entry point ----------------

    [STAThread]
    public static void Main(string[] args)
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Application.Run(new DR2CTrainer());
    }
}
'@

try {
    Add-Type -TypeDefinition $source -ReferencedAssemblies System.Windows.Forms, System.Drawing
} catch {
    [System.Windows.Forms.MessageBox]::Show("编译面板失败：`n$($_.Exception.Message)", 'DR2C Trainer') | Out-Null
    exit 2
}

[DR2CTrainer]::Main(@())

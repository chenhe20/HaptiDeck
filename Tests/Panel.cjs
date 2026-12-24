const { chromium } = require("playwright-core"),
  assert = require("assert"),
  path = require("path"),
  fs = require("fs");
(async () => {
  fs.mkdirSync(".build/parity", { recursive: true });
  const browser = await chromium.launch({ channel: "chrome" });
  let clips = [],
    checks = 0;
  for (const [width, mobile] of [
    [348, false],
    [320, true],
    [411, true],
    [360, true],
  ]) {
    const p = await browser.newPage({
      viewport: { width, height: 720 },
      locale: "zh-CN",
      hasTouch: mobile,
      deviceScaleFactor: 2,
    });
    let errors = [];
    p.on("pageerror", (e) => errors.push(e));
    await p.addInitScript((mobile) => {
      window.traceLog = [];
      const send = (s) => window.traceLog.push(s);
      if (mobile) window.HaptiDeck = { send };
      else window.chrome.webview = { postMessage: send, addEventListener() {} };
    }, mobile);
    await p.goto("file://" + path.resolve("portable/ui/Panel.html"));
    await p.evaluate(() => receive("init||1"));
    assert((await p.evaluate(() => traceLog))[0] === "ready");
    const click = (id) => p.locator('[data-do="' + id + '"]').click({ timeout: 2200 });
    const pick = async (id, num) => {
      const picker = p.locator('[data-select="' + id + '"]');
      if(!mobile) return picker.selectOption(String(num),{timeout:2200});
      await picker.click({timeout:2200});
      assert(await p.locator("#choices").isVisible());
      await p.locator('[data-option="'+num+'"]').click({timeout:2200});
      if (id==="pad" && await p.locator(".pair-art").count()) await click("back");
    };
    const inspect = async (name) => {
      const bad = await p.evaluate(() =>
        Array.from(
          document.querySelectorAll(
            "body,.row,.actions,.pick,.pair,.label,.history,.seg,footer,output,button,header,.right,.guide,.mix-step",
          ),
        )
          .filter(
            (e) => e.clientWidth + 2 < e.scrollWidth || e.getBoundingClientRect().right > innerWidth + 1,
          )
          .map((e) => [e.tagName, e.className, e.textContent.slice(0, 24), e.clientWidth, e.scrollWidth]),
      );
      if (bad.length) clips.push({ width, name, bad });
      checks++;
      if (width == 348 && !name.includes("en"))
        await p.locator("#panel").screenshot({ path: ".build/parity/" + name + ".png" });
    };
    for (const lang of ["zh", "en"]) {
      await p.evaluate((lang) => receive("lang|" + lang), lang === "zh" ? 1 : 2);
      for (let pad = 0; pad < 5; pad++) {
        const tag = lang + pad;
        await pick("pad", pad);
        await p.evaluate(() => receive("frame|1,0,0,0,0,0,0,0,0,0,0,0,0|"));
        await inspect(tag + "-waiting");
        if (mobile && !pad) {
          await p.evaluate(()=>receive("frame|1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,-1,0,0,0,5|"));
          assert.match(await p.locator(".scope").innerText(), /5%/);
          await inspect(tag+"-low-battery");
        }
        await p.evaluate(() => {
          for (let i = 0; i < 88; i++)
            receive(
              "frame|1,1,1," +
                Math.round(360 + 200 * Math.sin(i * 0.39) + 95 * Math.sin(i * 1.4)) +
                ",260,317,630,0,0,0,0,0,0|" +
                pads[pad],
            );
        });
        await inspect(tag + "-home");
        if (mobile && !pad) {
          await p.locator('[data-do="c1"]').locator("..").locator(".help").click();
          assert.match(await p.locator("#hint").innerText(), /USB.*(蓝牙增强|Enhanced Bluetooth)/);
          await p.locator('[data-do="c1"]').locator("..").locator(".help").click();
        }
        await p.evaluate(() => {
          for (const axes of [
            "0,850,0,0",
            "-900,0,0,0",
            "0,0,0,-890",
            "0,0,920,0",
            "0,850,0,0",
            "-900,0,0,0",
          ])
            receive("frame|1,1,1,450,200,260,350,0,0," + axes + "|");
        });
        assert.strictEqual(await p.locator(".history .stick").count(), 6);
        await inspect(tag + "-sticks");
        await p.evaluate(() => {
          for (let j = 0; j < 6; j++) receive("frame|1,1,1,450,200,260,350,0,512,0,0,0,0|");
        });
        await inspect(tag + "-loop");
        if (mobile && pad === 2) {
          await p.evaluate(() => receive("frame|1,0,1,360,100,200,0,460,512,0,0,0,0,1,3,0,0,0|Joy-Con 2 L + R"));
          assert.strictEqual(await p.locator("#trace strong").innerText(), lang === "zh" ? "四分之一拍循环" : "¼ loop");
          await inspect(tag + "-system-fx");
          for (const [spread,speed,zh,en] of [[92,-1,"声场 92%","Width 92%"],[0,85,"快收 · 重拍","Snap · Kick"],[0,20,"缓收 · 回声","Ease · Echo"]]) {
            await p.evaluate(pair => receive("frame|1,0,1,360,100,200,0,460,0,0,0,0,0,1,3,0,0,0,"+pair+"|Joy-Con 2 L + R"), [spread,speed]);
            assert.strictEqual(await p.locator("#trace strong").innerText(),lang === "zh" ? zh : en);
            await inspect(tag+"-field-"+speed);
          }
          await p.evaluate(() => receive("frame|1,1,1,450,200,260,350,0,0,0,0,0,0|"));
        }
        if (mobile) {
          for (const [button,axes,zh,en] of [
            [256,"0,0,0,0","双踩","Double kick"],[512,"0,0,0,0","军鼓滚奏","Snare roll"],
            [8,"0,0,0,0","三连击","Triplet roll"],[1,"0,0,0,0","拍手","Clap"],
            [0,"0,900,0,0","上滑音","Slide up"],[0,"0,0,0,-900","通鼓下滑","Tom slide"],
            [0,"0,0,-800,0","短回声鼓","Short dub"],[0,"900,0,0,0","脉冲贝斯","Pulse bass"],
            [1024,"0,0,0,0",pad ? "通鼓":"贝斯",pad ? "Tom":"Bass"]
          ]) {
            await p.evaluate(([b,a])=>receive("frame|1,0,1,220,0,0,0,0,"+b+","+a+",0,0,0,0,0,0,-1,2,0,0,-1,0,1,0|"),[button,axes]);
            assert.strictEqual(await p.locator("#trace strong").innerText(),lang==="zh"?zh:en);
          }
          await inspect(tag+"-instruments");
          await p.evaluate(()=>{lastKey=0;receive("frame|1,0,1,220,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,-1,2,0,0,-1,1,1,0|"+pads[pad])});
          assert.strictEqual(await p.locator("#trace").innerText(),await p.evaluate(()=>pads[pad]));
          await inspect(tag+"-idle");
        }
        await p.locator(".help").first().click();
        assert(await p.locator("#hint").isVisible());
        await click("fine");
        await inspect(tag + "-fine");
        await click("back");
        if (!pad) {
          await click("tab1");
          await inspect(tag + "-lights");
          await click("c2");
          await click("c2");
          await click("tab2");
          await inspect(tag + "-play");
          await pick("c10", 5);
          await click("c6");
          assert(!(await p.locator("[data-select=c10]").count()));
          await click("c6");
          await p.evaluate(() => receive("frame|0,0,0,0,0,0,0,0,0,0,0,0,0|"));
          await inspect(tag + "-jam");
        }
        if (pad === 2 || pad === 4) {
          await pick("c8", 6);
          await pick("c9", 8);
          await click("c7");
          assert(!(await p.locator("[data-select=c8]").count()));
          await click("c7");
          await click("c6");
          assert(await p.locator("[data-do=c7]").isDisabled());
          await click("c6");
        }
        assert.strictEqual(await p.locator('[data-do="fullmix"],[data-do="padlink"]').count(), 0);
        await click("settings");
        await inspect(tag + "-settings");
        const mix = p.locator('[data-do="fullmix"]'), next = p.locator('[data-do="mixNext"]');
        assert.strictEqual(await mix.count(), mobile ? 1 : 0);
        const link = p.locator('[data-do="padlink"]'), padNext = p.locator('[data-do="padNext"]');
        const enhanced = mobile && [0,3,4].includes(pad);
        assert.strictEqual(await link.count(), enhanced ? 1 : 0);
        if (!pad) {
          // The native bridges use different formats and permissions for mixing.
          // A message for one platform must never activate controls on the other.
          await p.evaluate(() => receive("mix|25|Speakers <img id=unsafe>"));
          const enable = p.locator('[data-do="enableMix"]');
          assert.strictEqual(await p.locator("#unsafe").count(), 0);
          assert.strictEqual(await enable.count(), mobile ? 0 : 1);
          if (mobile) {
            assert.strictEqual(await mix.getAttribute("aria-checked"), "false");
            assert.strictEqual(await link.getAttribute("aria-checked"), "false");
          } else {
            await p.evaluate(() => {
              receive("fullmix|install");
              receive("padlink|allow");
            });
            assert.strictEqual(await p.locator(".mix-step").count(), 0);
            await click("enableMix");
            assert(await p.evaluate(() => traceLog.includes("enableMix")));
            await inspect(tag + "-windows-mix");
            await p.evaluate(() => receive("mix|24|Speakers"));
            await click("retryMix");
            assert(await p.evaluate(() => traceLog.includes("retryMix")));
            await p.evaluate(() => receive("mix|"));
          }
        }
        if (enhanced) {
          const setLink = state => p.evaluate(s => receive("padlink|" + s), state);
          const stateText = () => link.locator("..").locator('[role="status"]').innerText();
          assert.strictEqual(await link.getAttribute("aria-checked"), "false");
          assert.strictEqual(await link.getAttribute("aria-label"), lang === "zh" ? "蓝牙增强" : "Enhanced Bluetooth");
          assert.strictEqual(await padNext.count(), 0);
          await link.locator("../..").locator(".help").click();
          assert.match(await p.locator("#hint").innerText(), /Shizuku.*DualSense.*Joy-Con/);
          await click("padlink");
          assert.strictEqual(await p.evaluate(() => traceLog.at(-1)), "padlink on");
          assert.strictEqual(await link.getAttribute("aria-checked"), "true");
          assert.match(await stateText(), /检查中|Checking/);
          await setLink("unknown");
          assert.match(await stateText(), /检查中|Checking/);
          for (const [state, expected] of [
            ["install", /安装 Shizuku|Get Shizuku/], ["start", /打开 Shizuku|Open Shizuku/],
            ["allow", /授权 HaptiDeck|Authorize HaptiDeck/], ["nearby", /允许附近设备|Allow nearby devices/],
            ["ready", /就绪|Ready/], ["active", /发送中|Sending/],
            ["unavailable", /此设备不支持蓝牙增强|Enhanced Bluetooth is unavailable/], ["failed", /重试|Retry/],
          ]) {
            await setLink(state);
            const actionable = !["ready", "active", "unavailable"].includes(state);
            assert.strictEqual(await padNext.count(), actionable ? 1 : 0);
            assert.strictEqual(await mix.getAttribute("aria-checked"), "false");
            assert.strictEqual(await link.getAttribute("aria-checked"), "true");
            const label = actionable ? await padNext.innerText() : state === "unavailable"
              ? await p.locator(".mix-step").innerText() : await stateText();
            assert.match(label, expected);
            if (state === "install" || state === "allow")
              assert.match(await p.locator(".mix-step").innerText(), /Shizuku.*超出蓝牙|Shizuku.*beyond Bluetooth/);
            if (state === "ready" || state === "active") assert.strictEqual(await p.locator(".mix-step").count(), 0);
            await inspect(tag + "-padlink-" + state);
            if (actionable) {
              await click("padNext");
              assert.strictEqual(await p.evaluate(() => traceLog.at(-1)), "padlink next");
            }
            if (!pad && ["install","start","allow"].includes(state)) {
              await p.evaluate(s => receive("fullmix|" + s), state);
              assert.strictEqual(await p.locator(".mix-step").count(), 1);
              assert.match(await p.locator(".mix-step").innerText(), /超出音频和蓝牙|beyond audio and Bluetooth/);
              assert.strictEqual(await padNext.count(), 0);
              assert.match(await next.innerText(), expected);
              await click("mixNext");
              assert.strictEqual(await p.evaluate(() => traceLog.at(-1)), "fullmix next");
              await inspect(tag + "-shared-" + state);
              await p.evaluate(() => receive("fullmix|off"));
              assert.strictEqual(await padNext.count(), 1);
            }
          }
          await setLink("active");
          await click("padlink");
          assert.strictEqual(await p.evaluate(() => traceLog.at(-1)), "padlink off");
          assert.strictEqual(await link.getAttribute("aria-checked"), "false");
          await setLink("off");
        }
        if (mobile && !pad) {
          const setMix = state => p.evaluate(s => receive("fullmix|" + s), state);
          const checked = () => mix.getAttribute("aria-checked");
          assert.strictEqual(await checked(), "false");
          assert.strictEqual(await p.locator(".mix-step").count(), 0);
          await click("fullmix");
          assert.strictEqual(await p.evaluate(() => traceLog.at(-1)), "fullmix on");
          assert.strictEqual(await checked(), "true");
          assert.strictEqual(await next.count(), 0);
          await p.evaluate(() => {
            receive("scope|2");
            receive("frame|1," + Array(24).fill(0).join(",") + ",1|");
          });
          const capture = p.locator('[data-do="capture"]');
          for (const [state, zh, en] of [
            ["install", "安装 Shizuku", "Get Shizuku"],
            ["start", "打开 Shizuku", "Open Shizuku"],
            ["allow", "授权 HaptiDeck", "Authorize HaptiDeck"],
            ["scope", "选择音频范围", "Choose audio scope"],
            ["ready", "允许系统声音", "Allow system audio"],
            ["connecting", "连接中", "Connecting"],
            ["active", "混音中", "Live"],
            ["failed", "重试", "Retry"],
            ["unavailable", "此设备不支持", "unavailable on this device"],
          ]) {
            await setMix(state);
            assert.strictEqual(await checked(), "true");
            const hasAction = !["connecting", "active", "unavailable"].includes(state);
            assert.strictEqual(await next.count(), hasAction ? 1 : 0);
            assert.strictEqual(await capture.count(), ["connecting", "active"].includes(state) ? 0 : 1);
            const text = await p.locator(hasAction ? '[data-do="mixNext"]' : '#panel [role="status"]').innerText();
            assert(text.includes(lang === "zh" ? zh : en), state + " " + text);
            if (state === "install" || state === "allow")
              assert.match(await p.locator(".mix-step").innerText(), /系统声音.*媒体和游戏.*本机.*Shizuku.*超出音频|system audio.*media and games.*this device.*Shizuku.*beyond audio/);
            if (state === "scope") {
              assert.match(await p.locator(".mix-step").innerText(), /全部应用|All apps/);
              assert.match(await p.locator('[data-do="scope"]').innerText(), /2/);
            }
            await inspect(tag + "-mix-" + state);
            if (hasAction) {
              await click("mixNext");
              assert.strictEqual(await p.evaluate(() => traceLog.at(-1)), "fullmix next");
              if (state === "scope") await p.evaluate(() => receive("scope|0"));
            }
          }
          await setMix("active");
          await click("fullmix");
          assert.strictEqual(await checked(), "false");
          assert.strictEqual(await p.evaluate(() => traceLog.at(-1)), "fullmix off");
          await setMix("off");
          assert.strictEqual(await capture.count(), 1);
          await p.evaluate(() => receive("frame|0,0,0,0,0,0,0,0,0,0,0,0,0|"));
        }
        if (mobile) {
          await click("scope");
          assert.strictEqual(await p.evaluate(()=>traceLog.at(-1)), "scope");
          await p.evaluate(()=>receive("scope|2"));
          assert.match(await p.locator('[data-do="scope"]').innerText(), /2/);
          await p.evaluate(()=>receive("scope|0"));
        }
        await click("master");
        if (mobile && !pad) {
          assert.strictEqual(await p.evaluate(()=>traceLog.at(-1)), "start");
          assert(!(await p.locator("#choices").isVisible()));
        } else assert(await p.evaluate(()=>traceLog.at(-1)==="stop" || traceLog.at(-1)==="start" || traceLog.at(-1).startsWith("height ")));
        await click("connect");
        const name = ["DualSense", "Pro2", "Joy2", "Pro", "Joy"][pad];
        assert(await p.evaluate((id) => traceLog.includes("art " + id), pad));
        await p.evaluate(
          (s) => receive(s),
          "art|" + pad + "|" + fs.readFileSync("Resources/Pairing/" + name + ".png", "base64"),
        );
        await p.locator(".pair-art img").evaluate((img) => img.decode());
        if (!mobile) await p.locator(".primary").hover();
        assert(
          await p
            .locator(".primary")
            .evaluate((el) => getComputedStyle(el).color !== getComputedStyle(el).backgroundColor),
        );
        await inspect(tag + "-connect");
        if (mobile && pad === 0) {
          await p.evaluate(()=>receive("frame|0,0,1,0,0,0,0,0,2,0,0,800,0,0,0,0,0,0,0,-1,0,0,0|DualSense"));
          assert.strictEqual(await p.locator("#trace .key").count(), 2);
          await inspect(tag+"-paired-paused");
          await p.evaluate(()=>receive("frame|0,0,1,0,0,0,0,0,2,0,0,800,0,0,0,0,0,0,0,-1,0,0,0,5|DualSense"));
          assert.doesNotMatch(await p.locator("#trace").innerText(), /5%/);
          await p.evaluate(()=>{ lastKey=0; receive("frame|0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,-1,0,0,0,5|DualSense"); });
          assert.match(await p.locator("#trace").innerText(), /5%/);
          await p.evaluate(()=>receive("frame|1,0,1,330,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,-1,2,0,0|DualSense"));
          assert.match(await p.locator("#trace").innerText(), /节拍震动|Haptics/);
          for(const [bit,flags,label] of [[18,0,/压音|Duck/],[17,1024,/复原|Reset/],[16,2048,/金属铃|Bell/],[22,4096,/倒带音|Rewind/],[22,12288,/爬升|Rise/],[0,1,/收音机|Radio/],[3,64,/低音弹跳|Bass bounce/],[12,128,/抽中频|Mid scoop/],[1,16,/下潜|Dive/],[5,32,/军鼓|Snare/]]) {
            await p.evaluate(([bit,flags])=>receive("frame|1,0,1,220,0,0,0,0,"+(1<<bit)+",0,0,0,0,0,0,0,0,0,0,-1,2,0,0,5,1,1,0,0,"+flags+",0,0,0,0|"),[bit,flags]);
            assert.match(await p.locator("#trace strong").innerText(),label);
          }
          await inspect(tag+"-input-over-low-battery");
          await p.evaluate(()=>{receive("frame|1,0,1,240,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,-1,2,0,0,5,1,1,0,0,0,0,0,0,0,1|");lastKey=0;update();});
          assert.match(await p.locator("#trace strong").innerText(),/收音机|Radio/);
          await p.evaluate(()=>receive("frame|1,0,1,240,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,-1,2,0,0,5,1,1,0,0,0,0,0,0,0,0|"));
          assert.match(await p.locator("#trace strong").innerText(),/5%/);
          await p.evaluate(()=>receive("frame|1,0,1,240,0,0,0,0,0,0,0,800,0,0,0,0,0,0,0,-1,2,0,0,5,1,1,0,0,0,6,0,77,0|"));
          assert.match(await p.locator("#trace strong").innerText(),/1\/6 · 77%/);
          await p.evaluate(()=>{lastKey=0;update();});
          assert.match(await p.locator("#trace strong").innerText(),/1\/6 · 77%/);
          await p.evaluate(()=>receive("frame|1,0,1,240,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,-1,2,0,0,5,1,1,0,0,0,0,0,0,0|"));
          assert.match(await p.locator("#trace strong").innerText(),/5%/);
          for(const [value,hint] of [[81,/空间 81%|Space 81%/],[-65,/回声鼓 65%|Dub 65%/]]) {
            await p.evaluate(v=>receive("frame|1,0,1,0,0,0,0,0,16384,0,0,0,0,0,0,0,0,0,0,-1,2,0,0,-1,1,1,1,"+v+"|"),value);
            assert.match(await p.locator("#trace strong").innerText(),hint);
            await inspect(tag+"-tilt-"+value);
          }
        }
        if(mobile && (pad===1||pad===2)) {
          await click("pair");
          assert.strictEqual(await p.evaluate(()=>traceLog.at(-1)),"pair");
          await p.evaluate(()=>receive("frame|0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0|需要附近设备权限"));
          assert.strictEqual(await p.locator("#bleError").innerText(), "需要附近设备权限");
          await p.evaluate(()=>receive("frame|0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,1|"));
          await inspect(tag+"-scan");
          await p.evaluate(()=>receive("frame|0,0,1,0,0,0,0,0,0,0,0,0,0,1,7,0,0,0|"));
          await inspect(tag+"-linked");
          await p.evaluate(()=>receive("frame|0,0,1,0,0,0,0,0,4,0,-900,0,0,1,7,0,0,0|"));
          assert.strictEqual(await p.locator("#trace .key").count(), 2);
          await inspect(tag+"-paused-input");
          assert.strictEqual(await p.locator('[data-do="source"]').count(), 0);
          await click("system");
          assert.strictEqual(await p.evaluate(()=>traceLog.at(-1)), "system");
          assert(!(await p.locator("#choices").isVisible()));
          await p.evaluate(()=>receive("frame|1,0,1,0,0,0,0,0,0,0,0,0,0,1,1,0,0,0,0,-1,1,0,0|"));
          assert.match(await p.locator("#trace").innerText(), /未收到音乐|No audio|No music signal/);
          assert(await p.locator(".tryBeat").isVisible());
          await inspect(tag+"-no-signal");
          await p.evaluate(()=>receive("frame|1,0,1,0,0,0,0,0,512,0,0,0,0,1,1,0,0,0,0,-1,1,0,0,-1,1|"));
          assert.match(await p.locator("#trace").innerText(), /四分切分|¼ gate/);
          for (const [buttons,ly,ry,label] of [[0,810,0,/向上扫频|Sweep up/],[0,0,-910,/减弱切分|Lighter/],
              [1,0,0,/收音机|Radio/],[16,0,0,/闭镲|Hi-hat/],[32,0,0,/军鼓|Snare/],
              [64,0,0,/808/],[128,0,0,/边击|Rim/],[32768,0,0,/节奏锁|Beat lock/],[4,0,0,/闪切|Band flip/],[8,0,0,/低音弹跳|Bass bounce/],[1024,0,0,/抽低音|Bass cut/]]) {
            await p.evaluate(([b,l,r])=>receive("frame|1,0,1,0,0,0,0,0,"+b+",0,"+l+",0,"+r+",1,1,0,0,0,0,-1,2,0,0,-1,1,1,1|"),[buttons,ly,ry]);
            assert.match(await p.locator("#trace strong").innerText(),label);
          }
          await p.evaluate(()=>receive("frame|1,0,1,0,0,0,0,0,3072,0,0,0,0,1,3,0,0,0,0,-1,2,0,0,-1,1,1,1,0,0,0,0,0,0,3072|"));
          assert.match(await p.locator("#trace strong").innerText(), /双侧蓄力|Dual charge/);
          await p.evaluate(()=>{lastKey=Date.now()-1500;});
          for(const [state,pattern] of [["8,4,66,80,0",/蓄力 66%|Build 66%/],["32,0,0,0,0",/落拍|Drop/],
              ["2,6,0,75,0",/1\/6 · 75%/],["260,0,0,0,-72",/抽高音 72%|Treble cut 72%/],["1024,0,0,0,0",/复原|Reset/]]) {
            await p.evaluate(v=>receive("frame|1,0,1,0,0,0,0,0,0,0,0,0,0,1,1,0,0,0,0,-1,2,0,0,-1,1,1,1,0,"+v+"|"),state);
            assert.match(await p.locator("#trace strong").innerText(),pattern);
            await inspect(tag+"-deck-"+state);
          }
          await inspect(tag+"-session");
          assert(!(await p.locator(".tryBeat").isVisible()));
          if (pad === 2) assert.match(await p.locator('[data-do="connect"]').innerText(), /仅左手|Left only/);
          await click("connect");
          await click("unpair");
          assert.strictEqual(await p.evaluate(()=>traceLog.at(-1)),"unpair");
        }
        await click("back");
      }
    }
    assert.deepStrictEqual(errors, []);
    await p.close();
  }
  console.log(checks + " layout checks, " + clips.length + " overflows", JSON.stringify(clips.slice(0, 4)));
  await browser.close();
  if (clips.length) process.exit(1);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});

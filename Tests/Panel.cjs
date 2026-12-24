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
            "body,.row,.actions,.pick,.pair,.label,.history,.seg,footer,output,button,header,.right,.guide",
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
        await click("settings");
        await inspect(tag + "-settings");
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
          assert.match(await p.locator("#trace").innerText(), /5%/);
          await p.evaluate(()=>receive("frame|1,0,1,330,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,-1,2,0,0|DualSense"));
          assert.match(await p.locator("#trace").innerText(), /节拍震动|Haptics/);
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
          for (const [buttons,ly,ry,label] of [[0,810,0,/向上扫频|Sweep up/],[0,0,-910,/低通|Low-pass/],
              [1,0,0,/电话音|Telephone/],[16,0,0,/闭镲|Hi-hat/],[32,0,0,/军鼓|Snare/],
              [64,0,0,/808/],[128,0,0,/边击|Rim/],[32768,0,0,/金属铃|Bell/],[4,0,0,/回声鼓|Dub hit/],[8,0,0,/三连切分|Triplets/],[1024,0,0,/低频突出|Bass/]]) {
            await p.evaluate(([b,l,r])=>receive("frame|1,0,1,0,0,0,0,0,"+b+",0,"+l+",0,"+r+",1,1,0,0,0,0,-1,2,0,0,-1,1,1,1|"),[buttons,ly,ry]);
            assert.match(await p.locator("#trace strong").innerText(),label);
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

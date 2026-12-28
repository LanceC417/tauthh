<template>
<header class="masthead">
    <div class="wrap header-inner">
      <a class="brand" href="/" aria-label="TauthH 首页"><img src="/assets/app-icon.png" alt="" width="36" height="36">TauthH</a>
      <nav aria-label="主导航"><a href="#features">功能</a><a href="#compatibility">兼容</a><a href="#help">帮助</a><a href="/privacy.html">隐私</a></nav>
    </div>
  </header>
  <main>
    <section class="wrap hero" aria-labelledby="headline">
      <div class="hero-copy">
        <p class="eyebrow"><span aria-hidden="true"></span> 鸿蒙离线两步验证器</p>
        <h1 id="headline" class="hero-title"><span class="hero-title__line">两步验证，</span><span class="hero-title__line">多一层保护<span class="accent">。</span></span></h1>
        <p class="lede">TauthH 是鸿蒙原生验证器。用相机或相册扫码添加，验证码在设备上离线生成，密钥保存在系统安全存储里。无需注册，不上传账号或备份。</p>
        <div class="actions"><a class="button" href="#features">看看怎么用 <span aria-hidden="true">↓</span></a><a class="quiet-link" href="#availability">查看上架状态</a></div>
      </div>
      <div class="hero-art" aria-hidden="true">
        <svg viewBox="0 0 440 310" fill="none" xmlns="http://www.w3.org/2000/svg">
          <defs><linearGradient id="ring" x1="56" y1="22" x2="370" y2="275" gradientUnits="userSpaceOnUse"><stop stop-color="#45647a"/><stop offset="1" stop-color="#2e6a61"/></linearGradient></defs>
          <circle cx="220" cy="156" r="141" stroke="url(#ring)" opacity=".42"/>
          <circle cx="220" cy="156" r="113" stroke="url(#ring)" opacity=".65"/>
          <circle cx="220" cy="156" r="87" stroke="url(#ring)"/>
          <path d="M220 91l55 24v36c0 29-19 52-55 68-36-16-55-39-55-68v-36l55-24Z" fill="#182b37" stroke="#91e4d0" stroke-width="2"/>
          <rect x="202" y="146" width="36" height="28" rx="5" fill="#91e4d0"/><path d="M210 146v-7a10 10 0 1 1 20 0v7" stroke="#91e4d0" stroke-width="3"/><path d="M220 155v9" stroke="#182b37" stroke-width="3" stroke-linecap="round"/>
          <circle cx="108" cy="71" r="5" fill="#91e4d0"/><circle cx="325" cy="196" r="4" fill="#91e4d0"/><circle cx="190" cy="237" r="3" fill="#91e4d0"/>
        </svg>
      </div>
    </section>
    <section id="features" class="wrap section" aria-labelledby="features-title">
      <p class="eyebrow">功能</p>
      <h2 id="features-title">从扫码添加到换手机</h2>
      <div class="features">
        <article><span aria-hidden="true">01</span><h3>用鸿蒙系统扫码，点按就能复制</h3><p>用系统相机扫码，或从相册选择二维码。首页能切换列表和卡片、搜索或置顶常用账号，支持深浅色和设备支持的原生沉浸光感。</p></article>
        <article><span aria-hidden="true">02</span><h3>验证码离线生成，密钥留在本机</h3><p>不用网络也能生成验证码。可以开启应用锁，由系统核验身份；也可以单独开启验证码页面防截屏。</p></article>
        <article><span aria-hidden="true">03</span><h3>换手机前，先导出加密备份</h3><p>导出自己的密码加密备份，换设备后在 TauthH 恢复。从其他验证器导入时，先看预览再确认，不覆盖已有账号。</p></article>
      </div>
    </section>
    <section id="screenshots" class="wrap section" aria-labelledby="screenshots-title">
      <p class="eyebrow">真机界面</p>
      <h2 id="screenshots-title">在账号列表查看和复制验证码</h2>
      <p class="gallery-note">截图中的账号和验证码为演示数据。</p>
      <div class="gallery">
        <figure><a href="/assets/screenshots/list.png" aria-label="查看原尺寸：TauthH 首页的账号列表与验证码"><img src="/assets/screenshots/list.png" alt="TauthH 首页的账号列表与验证码" width="1257" height="2048" loading="lazy" decoding="async"></a><figcaption>账号列表</figcaption></figure>
        <figure><a href="/assets/screenshots/settings.png" aria-label="查看原尺寸：TauthH 设置页的备份、迁移和安全选项"><img src="/assets/screenshots/settings.png" alt="TauthH 设置页的备份、迁移和安全选项" width="1257" height="2048" loading="lazy" decoding="async"></a><figcaption>设置</figcaption></figure>
        <figure><a href="/assets/screenshots/add.png" aria-label="查看原尺寸：TauthH 添加账号页面"><img src="/assets/screenshots/add.png" alt="TauthH 添加账号页面" width="1257" height="2048" loading="lazy" decoding="async"></a><figcaption>添加账号</figcaption></figure>
        <figure><a href="/assets/screenshots/edit.png" aria-label="查看原尺寸：TauthH 编辑账号页面"><img src="/assets/screenshots/edit.png" alt="TauthH 编辑账号页面" width="1257" height="2048" loading="lazy" decoding="async"></a><figcaption>编辑账号</figcaption></figure>
      </div>
    </section>
    <section id="compatibility" class="wrap section compatibility" aria-labelledby="compatibility-title">
      <p class="eyebrow">兼容性与迁移</p>
      <h2 id="compatibility-title">支持哪些验证码？怎么迁移？</h2>
      <div class="compatibility-grid">
        <article class="compatibility-card">
          <h3>标准 TOTP</h3>
          <p>支持 RFC 6238 的基于时间的一次性验证码。扫码或粘贴 <code>otpauth://totp/</code> 链接时，保留链接中的受支持参数；也可手动输入密钥。</p>
          <dl class="parameters">
            <div><dt>算法</dt><dd>HMAC-SHA-1、HMAC-SHA-256、HMAC-SHA-512</dd></div>
            <div><dt>位数</dt><dd>6、7、8 位</dd></div>
            <div><dt>周期</dt><dd>1–3600 秒的整数；默认 30 秒</dd></div>
            <div><dt>默认参数</dt><dd>SHA-1、6 位、30 秒</dd></div>
          </dl>
          <p class="compatibility-note">不支持计数器型 HOTP、Steam Guard 专用码、短信验证码、推送批准或硬件安全密钥。</p>
        </article>
        <article class="compatibility-card">
          <h3>从其他验证器迁移</h3>
          <p>先在旧验证器导出，再打开 TauthH 的「设置 → 从其他验证器导入」。</p>
          <dl class="migration-sources">
            <div><dt>Google Authenticator</dt><dd>在旧机选「转移账号 → 导出账号」，在 TauthH 进「Google Authenticator 迁移二维码」，用相机扫描或从相册逐张识别。支持同一批多张迁移码；该格式中的 TOTP 按 30 秒读取。</dd></div>
            <div><dt>2FAS</dt><dd>用「选择备份文件」导入兼容的明文或密码加密备份；已验证旧 iOS v1、v2 或 v4 的明文样例，不支持 v5。加密备份需原密码，当前只支持 ASCII 密码字符。</dd></div>
            <div><dt>Aegis</dt><dd>用「选择备份文件」导入兼容的明文或加密保险库 JSON；加密文件需原密码，且受设备能力与备份参数上限限制。</dd></div>
            <div><dt>Bitwarden Authenticator</dt><dd>用「选择备份文件」导入独立验证器的未加密 JSON 或兼容的 CSV；只导入 TOTP 信息，不支持加密导出。</dd></div>
            <div><dt>Ente Auth</dt><dd>未加密 <code>.txt</code> 可选文件，也可在「粘贴 otpauth 链接或文本」中粘贴内容。部分加密 v1 备份可在本机解密；若设备内存不足或备份不兼容，请改用文本导出。</dd></div>
            <div><dt>Authy / Microsoft Authenticator</dt><dd>不支持专有备份的一键迁移。请在各登录服务的安全设置中添加或重新绑定验证器。</dd></div>
          </dl>
          <p class="compatibility-note">先核对预览并试用新验证码，再清理旧账号。不要把迁移二维码、密钥或备份发给他人。</p>
        </article>
      </div>
    </section>
    <section id="availability" class="wrap section" aria-labelledby="availability-title">
      <div class="status">
        <div><p class="eyebrow">获取应用</p><h2 id="availability-title">已上线华为应用市场</h2><p>v0.5.7 已上线，在华为应用市场搜索 TauthH 即可直接安装。<a href="https://github.com/LanceC417/tauthh" style="color: inherit; text-decoration: underline">GitHub 源码</a>采用 MIT 许可证。安装请使用应用市场，项目不提供安装包或签名服务。源码更新候选 v0.5.8 包含安全修复和中英文适配，尚未提交新版审核；可用版本以应用市场实际展示为准。</p></div>
        <span class="badge"><span class="signal" aria-hidden="true"></span> v0.5.7 已上线</span>
      </div>
    </section>
    <section id="help" class="wrap section help" aria-labelledby="help-title">
      <div><p class="eyebrow">帮助</p><h2 id="help-title">使用前常见问题</h2><p>反馈问题时，不要发送密钥、验证码、备份文件或备份密码。</p></div>
      <div class="questions">
        <details><summary>验证码不对怎么办？</summary><p>先打开系统的自动日期和时间，确认你选的是正在登录的账号，再等下一组验证码出现后输入。</p></details>
        <details><summary>换设备前要做什么？</summary><p>先到「设置」导出加密备份，保管好文件和密码。拿到新设备后先恢复并试着登录，确认能用，再考虑移除旧设备上的账号。</p></details>
        <details><summary>支持哪些验证码？</summary><p>支持按时间更新的标准 TOTP。具体算法、位数和周期见<a href="#compatibility">兼容性与迁移</a>。</p></details>
        <details><summary>旧验证器的账号怎么迁移？</summary><p>按照<a href="#compatibility">旧验证器对应的步骤</a>导出和导入。确认新验证码能登录之前，先保留旧账号和服务提供的恢复码。</p></details>
        <details><summary>会自动同步或找回吗？</summary><p>不会。TauthH 不提供云同步，也不能重置备份密码。备份无法恢复时，请通过对应服务的恢复码或账号恢复流程重新绑定。</p></details>
      </div>
    </section>
  </main>
  <footer class="wrap footer"><p><strong>TauthH</strong> · 独立开发，非 Authy、Twilio 或华为官方产品。</p><a href="/privacy.html">隐私政策</a></footer>
</template>

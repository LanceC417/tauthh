<template>
<header class="masthead">
    <div class="wrap header-inner">
      <a class="brand" href="/" aria-label="TauthH 首页"><img src="/assets/app-icon.png" alt="" width="36" height="36">TauthH</a>
      <nav aria-label="主导航"><a href="#features">功能</a><a href="#help">帮助</a><a href="/privacy.html">隐私</a></nav>
    </div>
  </header>
  <main>
    <section class="wrap hero" aria-labelledby="headline">
      <div class="hero-copy">
        <p class="eyebrow"><span aria-hidden="true"></span> HarmonyOS 原生 · 离线两步验证</p>
        <h1 id="headline">验证码，<br>只在你手里<span class="accent">。</span></h1>
        <p class="lede">无需注册，也不用联网。添加账号后，TauthH 在设备上生成两步验证码；换设备前，你可以自行导出加密备份。</p>
        <div class="actions"><a class="button" href="#features">了解功能 <span aria-hidden="true">↓</span></a><a class="quiet-link" href="#availability">查看上架状态</a></div>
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
      <h2 id="features-title">只做两步验证该做的事</h2>
      <div class="features">
        <article><span aria-hidden="true">01</span><h3>扫码添加，点按复制</h3><p>用相机或相册识别二维码，也能粘贴验证链接或手动输入密钥。列表和卡片随时切换。</p></article>
        <article><span aria-hidden="true">02</span><h3>密钥存放在本机</h3><p>验证码不依赖网络，密钥存入系统安全存储。可开启应用锁和防截屏。</p></article>
        <article><span aria-hidden="true">03</span><h3>备份与迁移由你决定</h3><p>导出密码保护的备份。导入其他验证器的兼容数据时，先预览再确认，不覆盖已有账号。</p></article>
      </div>
    </section>
    <section id="screenshots" class="wrap section" aria-labelledby="screenshots-title">
      <p class="eyebrow">真机界面</p>
      <h2 id="screenshots-title">常用操作，一眼就能找到</h2>
      <p class="gallery-note">截图中的账号和验证码为演示数据。</p>
      <div class="gallery">
        <figure><a href="/assets/screenshots/list.png" aria-label="查看原尺寸：TauthH 首页的账号列表与验证码"><img src="/assets/screenshots/list.png" alt="TauthH 首页的账号列表与验证码" width="1257" height="2048" loading="lazy" decoding="async"></a><figcaption>账号列表</figcaption></figure>
        <figure><a href="/assets/screenshots/settings.png" aria-label="查看原尺寸：TauthH 设置页的备份、迁移和安全选项"><img src="/assets/screenshots/settings.png" alt="TauthH 设置页的备份、迁移和安全选项" width="1257" height="2048" loading="lazy" decoding="async"></a><figcaption>设置</figcaption></figure>
        <figure><a href="/assets/screenshots/add.png" aria-label="查看原尺寸：TauthH 添加账号页面"><img src="/assets/screenshots/add.png" alt="TauthH 添加账号页面" width="1257" height="2048" loading="lazy" decoding="async"></a><figcaption>添加账号</figcaption></figure>
        <figure><a href="/assets/screenshots/edit.png" aria-label="查看原尺寸：TauthH 编辑账号页面"><img src="/assets/screenshots/edit.png" alt="TauthH 编辑账号页面" width="1257" height="2048" loading="lazy" decoding="async"></a><figcaption>编辑账号</figcaption></figure>
      </div>
    </section>
    <section id="availability" class="wrap section" aria-labelledby="availability-title">
      <div class="status">
        <div><p class="eyebrow">获取应用</p><h2 id="availability-title">首版尚未上架</h2><p>首发候选 v0.5.7 已完成本轮验收，尚未在华为应用市场上架。官方安装链接会在上架后更新到这里。</p></div>
        <span class="badge"><span class="signal" aria-hidden="true"></span> 待上架</span>
      </div>
    </section>
    <section id="help" class="wrap section help" aria-labelledby="help-title">
      <div><p class="eyebrow">帮助</p><h2 id="help-title">使用前常见问题</h2><p>遇到问题时，请不要公开发送密钥、验证码、备份文件或备份密码。</p></div>
      <div class="questions">
        <details><summary>验证码不对怎么办？</summary><p>确认设备启用了自动日期和时间，检查选中的账号是否与登录服务一致，再试一个新生成的验证码。</p></details>
        <details><summary>换设备前要做什么？</summary><p>从设置导出加密备份，妥善保存文件和备份密码。先在新设备恢复并验证登录，确认无误后再移除旧设备上的账号。</p></details>
        <details><summary>支持哪些验证码？</summary><p>支持基于时间的一次性验证码（TOTP）。不支持基于计数器的 HOTP 账号、推送确认、短信验证码或硬件安全密钥。第三方备份格式不保证全部兼容。</p></details>
        <details><summary>旧验证器的账号怎么迁移？</summary><p>在原验证器导出后，从 TauthH 的「设置 → 从其他验证器导入」选择入口。Google Authenticator 批量迁移支持多张迁移码；Aegis、2FAS、Bitwarden Authenticator 和 Ente 仅支持兼容的导出格式。Ente 加密备份限兼容的 v1 格式；资源占用较高的备份可能受设备内存限制，可改用未加密文本导出。请先核对预览与验证码，再删除旧账号。</p></details>
        <details><summary>会自动同步或找回吗？</summary><p>不会。TauthH 不提供云同步，也不能重置备份密码。备份无法恢复时，请通过对应服务的恢复码或账号恢复流程重新绑定。</p></details>
      </div>
    </section>
  </main>
  <footer class="wrap footer"><p><strong>TauthH</strong> · 独立开发，非 Authy、Twilio 或华为官方产品。</p><a href="/privacy.html">隐私政策</a></footer>
</template>

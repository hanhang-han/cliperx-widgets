(function (root,factory) {
  'use strict';
  const api = factory(root);
  if (typeof module === 'object' && module.exports) module.exports = api;
  else { root.WeatherScene = api.WeatherScene; root.WeatherSceneDesign = api; }
})(typeof globalThis === 'object' ? globalThis : this,function (root) {
  'use strict';
  const FRAME_MS = 1000/30, PLAY_MS = 3600, PARTICLE_CAP = 30;
  const clamp = (value,low,high) => Math.min(high,Math.max(low,value));
  function weatherSceneKey(weather) {
    if (!weather) return 'empty';
    const code = weather.code;
    let kind = 'unknown';
    if (code === 0) kind = 'clear';
    else if (code === 1 || code === 2) kind = 'partly';
    else if (code === 3) kind = 'cloudy';
    else if (code === 45 || code === 48) kind = 'fog';
    else if ([51,53,55,56,57].includes(code)) kind = 'drizzle';
    else if ([61,63,65,66,67,80,81,82].includes(code)) kind = 'rain';
    else if ([71,73,75,77,85,86].includes(code)) kind = 'snow';
    else if ([95,96,97,99].includes(code)) kind = 'storm';
    return kind+'-'+(weather.isDay === 1 ? 'day' : weather.isDay === 0 ? 'night' : 'neutral');
  }
  function paletteForScene(key) {
    const kind = key.split('-')[0];
    if (kind === 'empty') return ['#17334d','#23485e','#355b6d'];
    if (kind === 'unknown') return ['#314858','#314858','#314858'];
    if (kind === 'rain' || kind === 'drizzle' || kind === 'storm') return ['#26394a','#405869','#557382'];
    if (kind === 'snow') return ['#405869','#607985','#8fa1a9'];
    if (kind === 'fog') return ['#4c6572','#687e89','#819299'];
    if (key.endsWith('-night')) return ['#152136','#20364d','#283f5b'];
    if (key.endsWith('-neutral')) return ['#314858','#3e5868','#56717e'];
    return ['#17334d','#28596e','#567d87'];
  }
  function particleLimitFor(key) {
    const kind = key.split('-')[0];
    return kind === 'storm' ? 30 : kind === 'rain' ? 22 : kind === 'drizzle' ? 12 : kind === 'snow' ? 18 : 0;
  }
  class WeatherScene {
    constructor(canvas) {
      this.canvas = canvas; this.context = canvas && canvas.getContext ? canvas.getContext('2d',{alpha:false}) : null;
      this.active = false; this.destroyed = false; this.reducedMotion = false; this.weather = null; this.key = 'empty';
      this.width = 420; this.height = 320; this.ratio = 1; this.elapsed = 0; this.lastDraw = null; this.raf = null;
      this.frame = now => {
        this.raf = null; if (!this.shouldAnimate()) return;
        if (this.lastDraw === null || now-this.lastDraw >= FRAME_MS) {
          if (this.lastDraw !== null) this.elapsed = Math.min(PLAY_MS,this.elapsed+Math.max(0,now-this.lastDraw));
          this.lastDraw = now; this.draw();
        }
        this.resume();
      };
      this.onResize = () => this.resize();
      if (this.context) {
        if (root.ResizeObserver) { this.observer = new root.ResizeObserver(this.onResize); this.observer.observe(canvas); }
        else if (root.addEventListener) root.addEventListener('resize',this.onResize);
        this.resize();
      }
    }
    resize() {
      if (!this.context || this.destroyed) return;
      const rect = this.canvas.getBoundingClientRect(); if (!rect.width || !rect.height) return;
      this.width = rect.width; this.height = rect.height;
      this.ratio = Math.min(root.devicePixelRatio || 1,2,Math.sqrt(1500000/(this.width*this.height)));
      this.canvas.width = Math.max(1,Math.round(this.width*this.ratio)); this.canvas.height = Math.max(1,Math.round(this.height*this.ratio)); this.draw();
    }
    setWeather(weather) { this.weather = weather; this.key = weatherSceneKey(weather); this.elapsed = 0; this.lastDraw = null; this.draw(); this.resume(); }
    setReducedMotion(value) { this.reducedMotion = Boolean(value); if (this.reducedMotion) this.pauseFrame(); else this.resume(); this.draw(); }
    setActive(value) {
      const changed = this.active !== Boolean(value); this.active = Boolean(value);
      if (!this.active) this.pauseFrame();
      else { if (changed) { this.elapsed = 0; this.draw(); } this.resume(); }
    }
    shouldAnimate() { return this.active && !this.destroyed && !this.reducedMotion && Boolean(this.context) && this.elapsed < PLAY_MS &&
      !['empty','unknown'].includes(this.key.split('-')[0]) && (!root.document || root.document.visibilityState !== 'hidden'); }
    resume() { if (this.shouldAnimate() && this.raf === null && root.requestAnimationFrame) this.raf = root.requestAnimationFrame(this.frame); }
    pauseFrame() { if (this.raf !== null && root.cancelAnimationFrame) root.cancelAnimationFrame(this.raf); this.raf = null; this.lastDraw = null; }
    destroy() { if (this.destroyed) return; this.destroyed = true; this.active = false; this.pauseFrame(); if (this.observer) this.observer.disconnect(); if (root.removeEventListener) root.removeEventListener('resize',this.onResize); }
    draw() {
      if (!this.context || this.destroyed) return;
      const ctx = this.context,w = this.width,h = this.height,key = this.key,kind = key.split('-')[0],phase = key.split('-')[1],colors = paletteForScene(key);
      const time = this.reducedMotion ? 0 : this.elapsed/1000;
      ctx.setTransform(this.ratio,0,0,this.ratio,0,0);
      const sky = ctx.createLinearGradient(0,0,0,h); sky.addColorStop(0,colors[0]); sky.addColorStop(.75,colors[1]); sky.addColorStop(1,colors[2]);
      ctx.fillStyle = sky; ctx.fillRect(0,0,w,h);
      if (kind === 'empty' || kind === 'unknown') return;
      ctx.save(); ctx.beginPath(); ctx.rect(w*.49,50,w*.51,Math.max(1,h-115)); ctx.clip();
      const celestial = kind === 'clear' || kind === 'partly';
      if (celestial && phase === 'day') this.sun(w-101,123);
      if (celestial && phase === 'night') { this.stars(time); this.moon(w-108,124); }
      if (kind !== 'fog') this.clouds(kind,time);
      if (kind === 'fog') this.fog(time);
      if (['rain','drizzle','storm'].includes(kind)) this.rain(kind,time);
      if (kind === 'snow') this.snow(time);
      if (kind === 'storm') this.lightning(time);
      ctx.restore();
    }
    sun(x,y) {
      const ctx = this.context,r = 36;
      const glow = ctx.createRadialGradient(x,y,r,x,y,85); glow.addColorStop(0,'#f7dc9e26'); glow.addColorStop(1,'#f7dc9e00'); ctx.fillStyle = glow; ctx.fillRect(x-85,y-85,170,170);
      ctx.fillStyle = '#fff5bd'; ctx.beginPath(); ctx.arc(x,y,r,0,Math.PI*2); ctx.fill();
    }
    moon(x,y) {
      const ctx = this.context; ctx.fillStyle = '#e2e5df'; ctx.beginPath(); ctx.arc(x,y,29,0,Math.PI*2); ctx.fill();
      ctx.fillStyle = '#7f97ab'; ctx.beginPath(); ctx.arc(x+11,y-3,27,0,Math.PI*2); ctx.fill();
    }
    stars(time) {
      const ctx = this.context,w = this.width;
      ctx.save(); ctx.fillStyle = '#d8e3ea';
      [[w-184,76],[w-70,60],[w-124,161],[w-24,126]].forEach((point,index) => { ctx.globalAlpha = .55+.15*Math.sin(time+index); ctx.beginPath(); ctx.arc(point[0],point[1],1,0,Math.PI*2); ctx.fill(); }); ctx.restore();
    }
    clouds(kind,time) {
      const ctx = this.context,w = this.width,cloudy = ['cloudy','rain','drizzle','storm','snow'].includes(kind);
      ctx.save(); ctx.filter = 'blur(8px)';
      const cloud = (x,y,width,alpha) => { const shade = ctx.createLinearGradient(0,y-18,0,y+18); shade.addColorStop(0,'#c8d4d4'); shade.addColorStop(1,'#dde1db00'); ctx.fillStyle = shade; ctx.globalAlpha = alpha; ctx.beginPath(); ctx.ellipse(x,y,width,17,0,0,Math.PI*2); ctx.fill(); };
      const drift = Math.sin(time*.65)*9;
      cloud(w-137+drift,114,90,.18); cloud(w-100+drift*.65,158,110,cloudy ? .52 : .30);
      if (cloudy) cloud(w-110-drift*.3,135,83,.28);
      ctx.restore();
    }
    fog(time) {
      const ctx = this.context,w = this.width; ctx.save(); ctx.filter = 'blur(6px)'; ctx.strokeStyle = '#c7d7dc44'; ctx.lineWidth = 9;
      for (let i=0;i<3;i++) { const x = w-193+Math.sin(time*.6+i)*9; ctx.beginPath(); ctx.moveTo(x,114+i*37); ctx.lineTo(w+10,114+i*37); ctx.stroke(); } ctx.restore();
    }
    rain(kind,time) {
      const ctx = this.context,w = this.width,count = particleLimitFor(this.key); ctx.strokeStyle = '#bcd8e980'; ctx.lineWidth = kind === 'drizzle' ? .65 : 1;
      for (let i=0;i<count;i++) { const x = w-190+(i*43%177),y = 65+((i*29+time*(kind === 'drizzle' ? 45 : 86))%154); ctx.beginPath(); ctx.moveTo(x,y); ctx.lineTo(x-3,y+11); ctx.stroke(); }
    }
    snow(time) {
      const ctx = this.context,w = this.width; ctx.fillStyle = '#e4edf3';
      for (let i=0;i<particleLimitFor(this.key);i++) { const x = w-192+(i*41%185)+Math.sin(time+i)*4,y = 60+((i*31+time*24)%156); ctx.beginPath(); ctx.arc(x,y,1.5+(i%2)*.5,0,Math.PI*2); ctx.fill(); }
    }
    lightning(time) {
      const ctx = this.context,x = this.width-113,y = 111;
      const alpha = this.reducedMotion ? .45 : time > .4 && time < .6 || time > 1.9 && time < 2.1 ? .85 : .12;
      ctx.save(); ctx.globalAlpha = alpha; ctx.fillStyle = '#f6eac2'; ctx.beginPath(); ctx.moveTo(x+23,y); ctx.lineTo(x+6,y+39); ctx.lineTo(x+21,y+39); ctx.lineTo(x+12,y+73); ctx.lineTo(x+37,y+26); ctx.lineTo(x+23,y+26); ctx.lineTo(x+36,y); ctx.closePath(); ctx.fill(); ctx.restore();
    }
  }
  return Object.freeze({WeatherScene,weatherSceneKey,paletteForScene,particleLimitFor,FRAME_MS,PLAY_MS,PARTICLE_CAP});
});

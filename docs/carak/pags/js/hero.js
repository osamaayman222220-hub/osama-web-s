// ============================================================================
// CARAK – كارك | Three.js Cinematic 3D Hero Scene
// Auto-parts engine, gears, brakes rendered in 3D with WebGL
// ============================================================================

(function () {
  'use strict';

  // Respect prefers-reduced-motion
  const prefersReduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  function initHero3D() {
    const canvas = document.getElementById('hero-canvas');
    if (!canvas) return;
    if (typeof THREE === 'undefined') {
      console.warn('CARAK: Three.js not loaded – using static fallback');
      showStaticFallback();
      return;
    }

    const W = canvas.offsetWidth;
    const H = canvas.offsetHeight;

    // ---- Renderer ----
    const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: true });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
    renderer.setSize(W, H);
    renderer.shadowMap.enabled = true;
    renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.2;

    // ---- Scene ----
    const scene = new THREE.Scene();
    scene.background = new THREE.Color(0x060d1a);
    scene.fog = new THREE.FogExp2(0x060d1a, 0.035);

    // ---- Camera ----
    const camera = new THREE.PerspectiveCamera(55, W / H, 0.1, 100);
    camera.position.set(0, 2, 10);

    // ---- Lights ----
    const ambientLight = new THREE.AmbientLight(0x112240, 0.6);
    scene.add(ambientLight);

    const redSpot = new THREE.PointLight(0xdc2626, 4, 20);
    redSpot.position.set(-4, 4, 4);
    scene.add(redSpot);

    const blueRim = new THREE.PointLight(0x1b3158, 3, 18);
    blueRim.position.set(5, 2, -4);
    scene.add(blueRim);

    const topLight = new THREE.DirectionalLight(0xffffff, 1.2);
    topLight.position.set(0, 10, 5);
    topLight.castShadow = true;
    scene.add(topLight);

    // ---- Materials ----
    const metalMat = new THREE.MeshStandardMaterial({
      color: 0x8899aa,
      metalness: 0.95,
      roughness: 0.15,
    });
    const redMat = new THREE.MeshStandardMaterial({
      color: 0xdc2626,
      metalness: 0.7,
      roughness: 0.2,
    });
    const darkMat = new THREE.MeshStandardMaterial({
      color: 0x1b3158,
      metalness: 0.8,
      roughness: 0.3,
    });
    const goldMat = new THREE.MeshStandardMaterial({
      color: 0xf59e0b,
      metalness: 0.9,
      roughness: 0.1,
      emissive: 0xf59e0b,
      emissiveIntensity: 0.15,
    });

    // ---- Helper: Gear ----
    function makeGear(toothCount, innerR, outerR, thickness, mat) {
      const shape = new THREE.Shape();
      const toothH = outerR - innerR;
      const toothW = (Math.PI * 2 * innerR) / toothCount / 2.2;

      for (let i = 0; i < toothCount; i++) {
        const ang = (i / toothCount) * Math.PI * 2;
        const nextAng = ((i + 0.5) / toothCount) * Math.PI * 2;
        const a1 = ang - toothW / (innerR * 2);
        const a2 = ang + toothW / (innerR * 2);
        const a3 = nextAng - toothW / (innerR * 2.5);
        const a4 = nextAng + toothW / (innerR * 2.5);

        if (i === 0) {
          shape.moveTo(Math.cos(a1) * innerR, Math.sin(a1) * innerR);
        }
        shape.lineTo(Math.cos(a1) * outerR, Math.sin(a1) * outerR);
        shape.lineTo(Math.cos(a2) * outerR, Math.sin(a2) * outerR);
        shape.lineTo(Math.cos(a3) * innerR, Math.sin(a3) * innerR);
        shape.lineTo(Math.cos(a4) * innerR, Math.sin(a4) * innerR);
      }
      shape.closePath();

      // Center hole
      const hole = new THREE.Path();
      for (let i = 0; i <= 32; i++) {
        const ang = (i / 32) * Math.PI * 2;
        const r = innerR * 0.35;
        if (i === 0) hole.moveTo(Math.cos(ang) * r, Math.sin(ang) * r);
        else hole.lineTo(Math.cos(ang) * r, Math.sin(ang) * r);
      }
      shape.holes.push(hole);

      const extSettings = {
        depth: thickness,
        bevelEnabled: true,
        bevelThickness: 0.04,
        bevelSize: 0.04,
        bevelSegments: 2,
      };
      const geo = new THREE.ExtrudeGeometry(shape, extSettings);
      geo.center();
      const mesh = new THREE.Mesh(geo, mat);
      mesh.castShadow = true;
      return mesh;
    }

    // ---- Helper: Bolt/Cylinder ----
    function makeBolt(r, h, mat) {
      const geo = new THREE.CylinderGeometry(r, r, h, 8);
      const mesh = new THREE.Mesh(geo, mat);
      mesh.castShadow = true;
      return mesh;
    }

    // ---- Helper: Brake Disc ----
    function makeBrakeDisc() {
      const group = new THREE.Group();
      // Main disc
      const discGeo = new THREE.CylinderGeometry(2.0, 2.0, 0.2, 48);
      const disc = new THREE.Mesh(discGeo, metalMat);
      group.add(disc);
      // Centre hub
      const hubGeo = new THREE.CylinderGeometry(0.65, 0.65, 0.35, 16);
      const hub = new THREE.Mesh(hubGeo, darkMat);
      group.add(hub);
      // Ventilation slots
      for (let i = 0; i < 12; i++) {
        const ang = (i / 12) * Math.PI * 2;
        const slotGeo = new THREE.CylinderGeometry(0.1, 0.1, 0.25, 6);
        const slot = new THREE.Mesh(slotGeo, darkMat);
        slot.position.set(Math.cos(ang) * 1.3, 0.05, Math.sin(ang) * 1.3);
        group.add(slot);
      }
      // Brake caliper
      const calGeo = new THREE.BoxGeometry(0.6, 0.5, 0.9);
      const caliper = new THREE.Mesh(calGeo, redMat);
      caliper.position.set(2.0, 0.1, 0);
      group.add(caliper);
      return group;
    }

    // ---- Helper: Engine Block (simplified) ----
    function makeEngineBlock() {
      const group = new THREE.Group();
      // Block body
      const blockGeo = new THREE.BoxGeometry(3.0, 2.0, 2.2);
      const block = new THREE.Mesh(blockGeo, darkMat);
      group.add(block);
      // Cylinder heads
      for (let i = 0; i < 4; i++) {
        const cylGeo = new THREE.CylinderGeometry(0.32, 0.32, 0.6, 12);
        const cyl = new THREE.Mesh(cylGeo, metalMat);
        cyl.position.set(-1.1 + i * 0.75, 1.3, 0);
        group.add(cyl);
        // Valve cover bolts
        for (let b = 0; b < 4; b++) {
          const ang = (b / 4) * Math.PI * 2;
          const bolt = makeBolt(0.06, 0.15, goldMat);
          bolt.position.set(
            -1.1 + i * 0.75 + Math.cos(ang) * 0.22,
            1.65,
            Math.sin(ang) * 0.22
          );
          group.add(bolt);
        }
      }
      // Oil pan
      const panGeo = new THREE.BoxGeometry(2.8, 0.4, 2.0);
      const pan = new THREE.Mesh(panGeo, metalMat);
      pan.position.set(0, -1.2, 0);
      group.add(pan);
      // Timing cover
      const covGeo = new THREE.BoxGeometry(0.3, 1.5, 1.8);
      const cov = new THREE.Mesh(covGeo, redMat);
      cov.position.set(1.65, 0, 0);
      group.add(cov);

      group.traverse(m => { if (m.isMesh) m.castShadow = true; });
      return group;
    }

    // ---- Helper: Coil Spring (suspension) ----
    function makeSpring() {
      const points = [];
      const turns = 8;
      const radius = 0.4;
      for (let i = 0; i <= turns * 32; i++) {
        const t = i / (turns * 32);
        const ang = t * turns * Math.PI * 2;
        points.push(
          new THREE.Vector3(Math.cos(ang) * radius, t * 3 - 1.5, Math.sin(ang) * radius)
        );
      }
      const curve = new THREE.CatmullRomCurve3(points);
      const tubGeo = new THREE.TubeGeometry(curve, turns * 32, 0.07, 8, false);
      const spring = new THREE.Mesh(tubGeo, metalMat);
      spring.castShadow = true;
      return spring;
    }

    // ---- Build Scene Objects ----
    const objects = []; // { mesh, rotAxis, rotSpeed, floatAmp, floatOff }

    // Large gear (centre)
    const gearBig = makeGear(18, 1.5, 2.0, 0.4, metalMat);
    gearBig.position.set(0, 0, 0);
    gearBig.rotation.x = Math.PI / 2;
    scene.add(gearBig);
    objects.push({ mesh: gearBig, rotAxis: 'y', rotSpeed: 0.3, floatAmp: 0.08, floatOff: 0 });

    // Medium gear (right)
    const gearMid = makeGear(12, 1.0, 1.35, 0.35, redMat);
    gearMid.position.set(3.3, 0.3, -0.5);
    gearMid.rotation.x = Math.PI / 2;
    scene.add(gearMid);
    objects.push({ mesh: gearMid, rotAxis: 'y', rotSpeed: -0.5, floatAmp: 0.1, floatOff: 1.2 });

    // Small gear (left-top)
    const gearSm = makeGear(8, 0.6, 0.85, 0.3, goldMat);
    gearSm.position.set(-2.8, 1.5, 1.0);
    gearSm.rotation.x = Math.PI / 2;
    scene.add(gearSm);
    objects.push({ mesh: gearSm, rotAxis: 'y', rotSpeed: 0.9, floatAmp: 0.12, floatOff: 0.6 });

    // Brake disc (back-left)
    const brakeDisc = makeBrakeDisc();
    brakeDisc.position.set(-4.5, -0.5, -1.5);
    brakeDisc.rotation.z = Math.PI / 2;
    scene.add(brakeDisc);
    objects.push({ mesh: brakeDisc, rotAxis: 'x', rotSpeed: 0.6, floatAmp: 0.09, floatOff: 2.0 });

    // Engine block (right-back)
    const engine = makeEngineBlock();
    engine.position.set(5.5, -0.8, -3.0);
    engine.rotation.y = -0.4;
    scene.add(engine);
    objects.push({ mesh: engine, rotAxis: null, rotSpeed: 0, floatAmp: 0.07, floatOff: 0.5 });

    // Suspension spring (left)
    const spring = makeSpring();
    spring.position.set(-6.0, 0, -1.0);
    scene.add(spring);
    objects.push({ mesh: spring, rotAxis: 'y', rotSpeed: 0.2, floatAmp: 0.14, floatOff: 1.8 });

    // Extra bolts scattered
    const boltPositions = [
      [2, 2, 1], [-1.5, 2.5, -1], [1, -1.8, 2], [-2, -1.5, 1.5],
      [4, 1.5, 0], [-3.5, 0, 2]
    ];
    boltPositions.forEach(([x, y, z], i) => {
      const bolt = makeBolt(0.15, 0.6, i % 2 === 0 ? metalMat : goldMat);
      bolt.position.set(x, y, z);
      bolt.rotation.z = Math.PI / 4;
      scene.add(bolt);
      objects.push({ mesh: bolt, rotAxis: 'z', rotSpeed: 0.5 + i * 0.1, floatAmp: 0.1 + i * 0.015, floatOff: i * 0.4 });
    });

    // Floating particles (metal chips)
    const partGeo = new THREE.BufferGeometry();
    const partCount = 180;
    const partPos = new Float32Array(partCount * 3);
    for (let i = 0; i < partCount; i++) {
      partPos[i * 3]     = (Math.random() - 0.5) * 20;
      partPos[i * 3 + 1] = (Math.random() - 0.5) * 10;
      partPos[i * 3 + 2] = (Math.random() - 0.5) * 14 - 2;
    }
    partGeo.setAttribute('position', new THREE.BufferAttribute(partPos, 3));
    const partMat = new THREE.PointsMaterial({ color: 0xdc2626, size: 0.06, sizeAttenuation: true, transparent: true, opacity: 0.7 });
    const particles = new THREE.Points(partGeo, partMat);
    scene.add(particles);

    // ---- Resize handler ----
    function onResize() {
      const W2 = canvas.offsetWidth;
      const H2 = canvas.offsetHeight;
      camera.aspect = W2 / H2;
      camera.updateProjectionMatrix();
      renderer.setSize(W2, H2);
    }
    window.addEventListener('resize', onResize);

    // ---- Mouse parallax ----
    let mouseX = 0, mouseY = 0;
    document.addEventListener('mousemove', e => {
      mouseX = (e.clientX / window.innerWidth - 0.5) * 2;
      mouseY = (e.clientY / window.innerHeight - 0.5) * 2;
    });

    // ---- Scroll parallax ----
    let scrollY = 0;
    window.addEventListener('scroll', () => { scrollY = window.scrollY; });

    // ---- Animation loop ----
    let startTime = Date.now();

    function animate() {
      requestAnimationFrame(animate);
      const t = (Date.now() - startTime) / 1000;

      if (!prefersReduced) {
        // Rotate each object
        objects.forEach(o => {
          if (o.rotAxis === 'y') o.mesh.rotation.y += o.rotSpeed * 0.012;
          if (o.rotAxis === 'x') o.mesh.rotation.x += o.rotSpeed * 0.012;
          if (o.rotAxis === 'z') o.mesh.rotation.z += o.rotSpeed * 0.012;
          // Float bob
          o.mesh.position.y += Math.sin(t + o.floatOff) * o.floatAmp * 0.003;
        });

        // Particle drift
        particles.rotation.y = t * 0.04;
        particles.rotation.x = t * 0.015;

        // Pulsing lights
        redSpot.intensity = 4 + Math.sin(t * 1.5) * 1.5;
        blueRim.intensity = 3 + Math.cos(t * 1.2) * 1.0;

        // Camera parallax
        camera.position.x += (mouseX * 1.5 - camera.position.x) * 0.03;
        camera.position.y += (-mouseY * 0.8 + 2 - camera.position.y) * 0.03;
        camera.position.y -= scrollY * 0.0008;
        camera.lookAt(0, 0, 0);
      }

      renderer.render(scene, camera);
    }

    animate();
  }

  function showStaticFallback() {
    const fb = document.getElementById('hero-fallback');
    if (fb) fb.style.display = 'block';
    const cv = document.getElementById('hero-canvas');
    if (cv) cv.style.display = 'none';
  }

  // ---- Intro text animations ----
  function animateHeroText() {
    if (prefersReduced) return;
    const els = document.querySelectorAll('.hero3d-animate');
    els.forEach((el, i) => {
      el.style.opacity = '0';
      el.style.transform = 'translateY(30px)';
      el.style.transition = `opacity 0.7s ease ${0.3 + i * 0.15}s, transform 0.7s ease ${0.3 + i * 0.15}s`;
      setTimeout(() => {
        el.style.opacity = '1';
        el.style.transform = 'translateY(0)';
      }, 100);
    });
  }

  // ---- Scroll reveal ----
  function initScrollReveal() {
    if (prefersReduced) return;
    const obs = new IntersectionObserver((entries) => {
      entries.forEach(entry => {
        if (entry.isIntersecting) {
          entry.target.classList.add('revealed');
          obs.unobserve(entry.target);
        }
      });
    }, { threshold: 0.1 });

    document.querySelectorAll('.reveal-on-scroll').forEach(el => {
      el.style.opacity = '0';
      el.style.transform = 'translateY(24px)';
      obs.observe(el);
    });
  }

  function bootHero() {
    initHero3D();
    animateHeroText();
    initScrollReveal();
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', bootHero);
  } else {
    bootHero();
  }
})();

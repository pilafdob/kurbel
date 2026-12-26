// Turning the crank moves the movie. One turn is eight pictures, as on early cameras.
(function () {
  var byId = document.getElementById.bind(document), crank = byId('crank'), arm = byId('arm'), grip = byId('grip'), button = byId('turn');
  var still = byId('still'), screen = byId('screen'), brush = screen.getContext('2d');
  var last = 40, at = 0, running = 0, calm = matchMedia('(prefers-reduced-motion: reduce)'), pictures = [];
  document.documentElement.classList.add('js');
  button.hidden = byId('turn-hint').hidden = false;

  // The other 40 pictures are fetched when someone is about to turn the crank.
  function load() {
    if (pictures.length) return;
    for (var i = 0; i <= last; i++) {
      pictures[i] = new Image();
      pictures[i].onload = draw;
      pictures[i].src = still.src.replace('00.webp', (i < 10 ? '0' : '') + i + '.webp');
    }
  }
  function draw() {
    // Until a picture has arrived, the nearest one before it stands in.
    for (var i = Math.round(at); i >= 0; i--) if (pictures[i] && pictures[i].complete && pictures[i].naturalWidth) {
      brush.drawImage(pictures[i], 0, 0, screen.width, screen.height);
      screen.hidden = false; still.classList.add('hidden');
      return;
    }
  }
  function show(position) {
    at = Math.max(0, Math.min(last, position));
    draw();
    // The crank is seen from above, as in the logo, so its handle swings up and down.
    var y = (46 - 26 * Math.cos(at * Math.PI / 4)).toFixed(2);
    arm.setAttribute('d', 'M2 46 H27 V' + y + ' H36');
    grip.setAttribute('d', 'M41 ' + y + ' H56');
    if (!running) button.textContent = at >= last ? 'Wind back' : 'Turn the crank';
  }
  function run(to) {
    var from = at, start = 0, length = Math.abs(to - from) * 80; // the movie's own speed
    if (calm.matches || !length) return show(to);
    running = requestAnimationFrame(function step(now) {
      start = start || now;
      var part = Math.min(1, (now - start) / length);
      running = part < 1 ? requestAnimationFrame(step) : 0;
      show(from + (to - from) * part);
    });
  }
  function halt() { cancelAnimationFrame(running); running = 0; }
  ['pointerenter', 'focus'].forEach(function (name) { button.addEventListener(name, load); crank.addEventListener(name, load); });
  button.addEventListener('click', function () {
    load();
    if (running) { halt(); return show(Math.round(at)); }
    var to = at >= last ? 0 : last;
    button.textContent = 'Stop';
    run(to);
    if (!running) show(at);
  });

  // Pull the handle: one full swing down and up is one turn.
  var pulled = null;
  crank.addEventListener('pointerdown', function (event) {
    load(); halt(); pulled = event.clientY; crank.setPointerCapture(event.pointerId); event.preventDefault();
  });
  crank.addEventListener('pointermove', function (event) {
    if (pulled === null) return;
    show(at + Math.abs(event.clientY - pulled) / (crank.getBoundingClientRect().height * .76) * 4);
    pulled = event.clientY;
  });
  function release() { if (pulled !== null) { pulled = null; show(Math.round(at)); } }
  crank.addEventListener('pointerup', release);
  crank.addEventListener('pointercancel', release);

  // Without this script, the link opens the movie by itself.
  var play = byId('play'), movie;
  play.setAttribute('role', 'button');
  play.addEventListener('keydown', function (event) { if (event.key === ' ') { event.preventDefault(); play.click(); } });
  play.addEventListener('click', function (event) {
    event.preventDefault();
    if (!movie) {
      movie = document.createElement('video');
      movie.src = play.href; movie.muted = movie.playsInline = true; movie.width = 720; movie.height = 900;
      movie.poster = byId('movie').firstChild.src;
      movie.setAttribute('aria-label', 'The rendered movie, four seconds, no sound');
      movie.addEventListener('play', function () { play.textContent = 'Pause'; });
      movie.addEventListener('pause', function () { play.textContent = movie.ended ? 'Play again' : 'Play the movie'; });
      byId('movie').replaceChildren(movie);
    }
    if (movie.paused) movie.play(); else movie.pause();
  });
})();

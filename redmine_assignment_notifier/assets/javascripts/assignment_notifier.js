(function () {
  'use strict';

  /* ------------------------------------------------------------------ *
   * Configurações injetadas pelo servidor via meta tags ou fallbacks     *
   * ------------------------------------------------------------------ */
  function getSetting(key, fallback) {
    var meta = document.querySelector('meta[name="an-' + key + '"]');
    return meta ? meta.getAttribute('content') : fallback;
  }

  var pollingInterval = parseInt(getSetting('polling-interval', '30'), 10) * 1000;
  var soundEnabled    = getSetting('sound-enabled', 'true') !== 'false';
  var soundType       = getSetting('sound-type', 'double_tone');

  /* AudioContext — criado no primeiro clique em qualquer lugar da página */
  var audioCtx = null;

  function ensureAudioContext() {
    if (audioCtx) return;
    var AC = window.AudioContext || window.webkitAudioContext;
    if (!AC) return;
    audioCtx = new AC();
    if (audioCtx.state === 'suspended') audioCtx.resume();
  }

  function tone(ctx, frequency, startTime, duration, volume) {
    var oscillator = ctx.createOscillator();
    var gainNode   = ctx.createGain();
    oscillator.connect(gainNode);
    gainNode.connect(ctx.destination);
    oscillator.type = 'sine';
    oscillator.frequency.setValueAtTime(frequency, startTime);
    gainNode.gain.setValueAtTime(0, startTime);
    gainNode.gain.linearRampToValueAtTime(volume || 0.3, startTime + 0.02);
    gainNode.gain.linearRampToValueAtTime(0, startTime + duration);
    oscillator.start(startTime);
    oscillator.stop(startTime + duration);
  }

  /* ------------------------------------------------------------------ *
   * Sons disponíveis                                                     *
   * ------------------------------------------------------------------ */
  var sounds = {
    double_tone: function (ctx) {
      var t = ctx.currentTime;
      tone(ctx, 784, t,        0.18);
      tone(ctx, 988, t + 0.22, 0.22);
    },
    simple_beep: function (ctx) {
      var t = ctx.currentTime;
      tone(ctx, 880, t, 0.15);
    },
    triple_bell: function (ctx) {
      var t = ctx.currentTime;
      tone(ctx, 523, t,        0.12);
      tone(ctx, 659, t + 0.15, 0.12);
      tone(ctx, 784, t + 0.30, 0.18);
    },
    urgent: function (ctx) {
      var t = ctx.currentTime;
      tone(ctx, 1046, t,        0.10, 0.4);
      tone(ctx, 1046, t + 0.13, 0.10, 0.4);
      tone(ctx, 1319, t + 0.26, 0.20, 0.4);
    }
  };

  function playNotificationSound() {
    if (!soundEnabled || !audioCtx) return;
    var fn = sounds[soundType] || sounds['double_tone'];
    if (audioCtx.state === 'running') {
      fn(audioCtx);
    } else {
      audioCtx.resume().then(function () { fn(audioCtx); }).catch(function () {});
    }
  }

  /* ------------------------------------------------------------------ *
   * Badge e rótulo do botão                                             *
   * ------------------------------------------------------------------ */
  function updateBadge(count) {
    var badge = document.getElementById('assignment-bell-badge');
    var label = document.getElementById('assignment-bell-label');
    var btn   = document.getElementById('assignment-bell-btn');

    if (badge) {
      badge.textContent = count;
      if (count > 0) {
        badge.classList.remove('hidden');
      } else {
        badge.classList.add('hidden');
      }
    }

    if (label) {
      if (count > 0) {
        label.textContent = count + (count > 1 ? ' novas' : ' nova');
      } else {
        label.textContent = 'Notificações';
      }
    }

    if (btn) {
      if (count > 0) {
        btn.classList.add('has-unread');
      } else {
        btn.classList.remove('has-unread');
      }
    }
  }

  /* ------------------------------------------------------------------ *
   * Toggle resumo IA — delegado (conteúdo carregado via AJAX)          *
   * ------------------------------------------------------------------ */
  function bindAiToggles(container) {
    var toggles = container.querySelectorAll('.bell-ai-toggle');
    toggles.forEach(function (btn) {
      btn.addEventListener('click', function (e) {
        e.stopPropagation();
        var body    = btn.parentNode.querySelector('.bell-ai-body');
        var expanded = btn.getAttribute('data-expanded') === 'true';
        if (body) {
          body.style.display = expanded ? 'none' : 'block';
        }
        btn.setAttribute('data-expanded', expanded ? 'false' : 'true');
        btn.classList.toggle('expanded', !expanded);
      });
    });
  }

  /* ------------------------------------------------------------------ *
   * Toggle dropdown                                                      *
   * ------------------------------------------------------------------ */
  function loadDropdown() {
    var dropdown = document.getElementById('assignment-bell-dropdown');
    if (!dropdown) return;

    fetch('/assignment_notifications/dropdown', {
      credentials: 'same-origin',
      headers: {
        'X-Requested-With': 'XMLHttpRequest',
        'Accept': 'text/html'
      }
    })
      .then(function (res) { return res.ok ? res.text() : null; })
      .then(function (html) {
        if (!html) return;
        dropdown.innerHTML = html;

        /* Sincroniza badge com o conteúdo real do dropdown */
        var items = dropdown.querySelectorAll('.bell-item--unread');
        updateBadge(items.length);
        previousCount = items.length;

        /* Ativa os toggles de IA no novo conteúdo */
        bindAiToggles(dropdown);
      })
      .catch(function () {});
  }

  function initBellToggle() {
    var btn      = document.getElementById('assignment-bell-btn');
    var dropdown = document.getElementById('assignment-bell-dropdown');

    if (!btn || !dropdown) return;

    btn.addEventListener('click', function (e) {
      e.stopPropagation();
      ensureAudioContext(); /* stopPropagation impede o listener do document; chama direto aqui */
      var isHidden = dropdown.classList.contains('hidden');
      dropdown.classList.toggle('hidden');
      if (isHidden) loadDropdown();
    });

    document.addEventListener('click', function (e) {
      if (!dropdown.contains(e.target) && e.target !== btn) {
        dropdown.classList.add('hidden');
      }
    });
  }

  /* ------------------------------------------------------------------ *
   * Polling                                                              *
   * ------------------------------------------------------------------ */
  var previousCount = null;

  function pollUnreadCount() {
    fetch('/assignment_notifications/unread_count', {
      credentials: 'same-origin',
      headers: {
        'X-Requested-With': 'XMLHttpRequest',
        'Accept':           'application/json'
      }
    })
      .then(function (res) {
        if (!res.ok) return;
        return res.json();
      })
      .then(function (data) {
        if (!data) return;

        var count = data.count || 0;

        if (previousCount !== null && count > previousCount) {
          playNotificationSound();
        }

        previousCount = count;
        updateBadge(count);
      })
      .catch(function () {
        /* silencioso — não interrompe o usuário por falha de rede */
      });
  }

  /* ------------------------------------------------------------------ *
   * Init                                                                 *
   * ------------------------------------------------------------------ */
  document.addEventListener('DOMContentLoaded', function () {
    initBellToggle();
    pollUnreadCount();
    setInterval(pollUnreadCount, pollingInterval);

    /* Cria AudioContext no primeiro clique em qualquer lugar da página */
    document.addEventListener('click', ensureAudioContext, { once: true });
  });
})();

// mini007 landing page: the reactive dot field behind the hero, the class
// picker and the install copy button. Loaded only on index.html.
(function () {
  "use strict";

  var reduceMotion = window.matchMedia &&
    window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  // ---------------------------------------------------------------------
  // Dot field: a grid of faint dots; the ones near the pointer light up
  // amber and fade out slowly, leaving a short trail.
  // ---------------------------------------------------------------------
  function initField() {
    var hero = document.getElementById("m7-hero");
    var field = hero && hero.querySelector(".m7-field");
    if (!field) return;

    var CELL = 30;
    var cols = 0, rows = 0, cells = [], lit = [];

    function build() {
      var c = Math.ceil(hero.clientWidth / CELL);
      var r = Math.ceil(hero.clientHeight / CELL);
      if (c === cols && r === rows) return;
      cols = c; rows = r; lit = [];
      field.style.gridTemplateColumns = "repeat(" + cols + ", " + CELL + "px)";
      field.style.gridAutoRows = CELL + "px";
      var frag = document.createDocumentFragment();
      cells = new Array(cols * rows);
      for (var i = 0; i < cells.length; i++) {
        cells[i] = document.createElement("i");
        frag.appendChild(cells[i]);
      }
      field.replaceChildren(frag);
    }

    function light(x, y) {
      for (var k = 0; k < lit.length; k++) lit[k].className = "";
      lit = [];
      var cx = Math.floor(x / CELL), cy = Math.floor(y / CELL);
      for (var dy = -2; dy <= 2; dy++) {
        for (var dx = -2; dx <= 2; dx++) {
          var col = cx + dx, row = cy + dy;
          if (col < 0 || row < 0 || col >= cols || row >= rows) continue;
          var d = Math.sqrt(dx * dx + dy * dy);
          if (d > 2.3) continue;
          var cell = cells[row * cols + col];
          cell.className = d < 0.5 ? "on" : d < 1.5 ? "near" : "far";
          lit.push(cell);
        }
      }
    }

    build();
    window.addEventListener("resize", build);
    if (reduceMotion) return;

    var pending = null;
    hero.addEventListener("pointermove", function (e) {
      var rect = hero.getBoundingClientRect();
      pending = [e.clientX - rect.left, e.clientY - rect.top];
      window.requestAnimationFrame(function () {
        if (pending) { light(pending[0], pending[1]); pending = null; }
      });
    });
    hero.addEventListener("pointerleave", function () {
      for (var k = 0; k < lit.length; k++) lit[k].className = "";
      lit = [];
    });
  }

  // ---------------------------------------------------------------------
  // Class picker: each class in the list shows its code example
  // ---------------------------------------------------------------------
  function initTabs() {
    var tabs = Array.prototype.slice.call(
      document.querySelectorAll(".m7-picker [role='tab']")
    );
    if (!tabs.length) return;

    function select(tab, focus) {
      tabs.forEach(function (t) {
        var on = t === tab;
        t.setAttribute("aria-selected", on ? "true" : "false");
        t.tabIndex = on ? 0 : -1;
        var panel = document.getElementById(t.getAttribute("aria-controls"));
        if (panel) panel.hidden = !on;
      });
      if (focus) tab.focus();
    }

    tabs.forEach(function (tab, i) {
      tab.addEventListener("click", function () { select(tab, false); });
      tab.addEventListener("keydown", function (e) {
        var next = null;
        if (e.key === "ArrowDown" || e.key === "ArrowRight") next = tabs[(i + 1) % tabs.length];
        if (e.key === "ArrowUp" || e.key === "ArrowLeft") next = tabs[(i - 1 + tabs.length) % tabs.length];
        if (e.key === "Home") next = tabs[0];
        if (e.key === "End") next = tabs[tabs.length - 1];
        if (next) { e.preventDefault(); select(next, true); }
      });
    });
  }

  // ---------------------------------------------------------------------
  // Copy buttons with a data-copy attribute
  // ---------------------------------------------------------------------
  function initCopy() {
    document.querySelectorAll("[data-copy]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var text = btn.getAttribute("data-copy");
        if (!navigator.clipboard) return;
        navigator.clipboard.writeText(text).then(function () {
          btn.classList.add("copied");
          btn.setAttribute("aria-label", "Copied");
          setTimeout(function () {
            btn.classList.remove("copied");
            btn.setAttribute("aria-label", "Copy install command");
          }, 1600);
        });
      });
    });
  }

  function init() { initField(); initTabs(); initCopy(); }
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init);
  } else {
    init();
  }
})();

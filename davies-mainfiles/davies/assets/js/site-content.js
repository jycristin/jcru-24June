/* Jcru site content overlay: applies admin-published order/additions.
   Static HTML remains the fallback + SEO source. Public read of
   siteContent/published only; writes are rules-restricted to Cristin. */
(function () {
  var URL_ = "https://firestore.googleapis.com/v1/projects/jcru-accounts/databases/(default)/documents/siteContent/published";
  function val(v) {
    if (!v) return null;
    if ("stringValue" in v) return v.stringValue;
    if ("booleanValue" in v) return v.booleanValue;
    if ("arrayValue" in v) return (v.arrayValue.values || []).map(val);
    if ("mapValue" in v) { var o = {}; var f = v.mapValue.fields || {}; for (var k in f) o[k] = val(f[k]); return o; }
    return null;
  }
  function reorder(parent, items, order, keyFn) {
    if (!parent || !order || !order.length) return;
    var map = {}; items.forEach(function (el) { map[keyFn(el)] = el; });
    order.forEach(function (k) { if (map[k]) parent.appendChild(map[k]); });
  }
  function ytId(el) {
    return el.getAttribute("data-youtube-id") ||
      ((el.getAttribute("data-youtube-url") || el.querySelector("[data-youtube-url]")?.getAttribute("data-youtube-url") || "").split("/").pop());
  }
  function addVideos(page, added, order) {
    var cards = Array.from(document.querySelectorAll(".filter-grid-item[data-youtube-id]"));
    if (!cards.length || !added) return;
    var parent = cards[0].parentNode, tpl = cards[0];
    added.filter(function (v) { return v.page === page && v.visible !== false; }).forEach(function (v) {
      if (document.querySelector('[data-youtube-id="' + v.id + '"]')) return;
      var c = tpl.cloneNode(true);
      c.setAttribute("data-youtube-id", v.id);
      c.setAttribute("data-category", v.category || "corporate-films");
      var img = c.querySelector("img"); if (img) { img.src = "https://img.youtube.com/vi/" + v.id + "/maxresdefault.jpg"; img.alt = v.title || ""; }
      var sub = c.querySelector(".infor_sub"); if (sub) sub.textContent = v.categoryLabel || "Corporate Films";
      var name = c.querySelector(".infor_name"); if (name) name.textContent = v.title || "";
      var seo = c.querySelector(".seo-hidden-desc"); if (seo) seo.remove();
      parent.appendChild(c);
    });
    var all = Array.from(parent.querySelectorAll(".filter-grid-item[data-youtube-id]"));
    reorder(parent, all, order, ytId);
    var hidden = (added || []).filter(function (v) { return v.visible === false; }).map(function (v) { return v.id; });
    all.forEach(function (el) { if (hidden.includes(ytId(el))) el.style.display = "none"; });
  }
  fetch(URL_).then(function (r) { return r.ok ? r.json() : null; }).then(function (doc) {
    if (!doc || !doc.fields) return;
    var d = {}; for (var k in doc.fields) d[k] = val(doc.fields[k]);
    var page = location.pathname.includes("workspvt") ? "workspvt" : "works";
    addVideos(page, d.addedVideos, page === "workspvt" ? d.workspvtOrder : d.worksOrder);
    // Home Selected Work stack
    var stack = document.querySelector(".work-list");
    if (stack) reorder(stack, Array.from(stack.children), d.selectedOrder, ytId);
    // Partners marquee: reorder each sequence identically
    document.querySelectorAll("img[src*='assets/images/brand/']").forEach(function () {});
    var seqs = {};
    document.querySelectorAll("img[src*='assets/images/brand/']").forEach(function (img) {
      var p = img.parentNode; (seqs[p] = seqs[p] || []).push(img);
    });
    Object.values(seqs).forEach(function (imgs) {
      if (imgs.length < 2) return;
      reorder(imgs[0].parentNode, imgs, d.partnersOrder, function (img) {
        return img.getAttribute("src").split("/").pop().replace(".svg", "");
      });
    });
    // Testimonials
    var tw = document.querySelector(".swiper-testimonial-premium .swiper-wrapper");
    if (tw) reorder(tw, Array.from(tw.children), d.testimonialsOrder, function (el) {
      var n = el.querySelector(".name"); return n ? n.textContent.trim() : "";
    });
  }).catch(function () { /* static fallback */ });
})();

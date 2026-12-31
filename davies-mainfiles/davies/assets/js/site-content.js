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
  function deletedIds(added, page) {
    return (added || []).filter(function (v) { return v.page === page && v.kind === "deleted"; })
      .map(function (v) { return v.id; });
  }
  function hiddenIds(added, page) {
    return (added || []).filter(function (v) { return v.page === page && v.visible === false; })
      .map(function (v) { return v.id; });
  }
  function addVideos(page, added, order) {
    var cards = Array.from(document.querySelectorAll(".filter-grid-item[data-youtube-id]"));
    if (!cards.length || !added) return;
    var parent = cards[0].parentNode, tpl = cards[0];
    added.filter(function (v) { return v.page === page && v.visible !== false && v.kind !== "visibility"; }).forEach(function (v) {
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
    var hidden = hiddenIds(added, page), deleted = deletedIds(added, page);
    all.forEach(function (el) {
      if (deleted.includes(ytId(el))) el.remove();
      else if (hidden.includes(ytId(el))) el.style.display = "none";
    });
  }
  fetch(URL_, { cache: "no-store" }).then(function (r) { return r.ok ? r.json() : null; }).then(function (doc) {
    if (!doc || !doc.fields) return;
    var d = {}; for (var k in doc.fields) d[k] = val(doc.fields[k]);
    var page = location.pathname.includes("workspvt") ? "workspvt" : "works";
    addVideos(page, d.addedVideos, page === "workspvt" ? d.workspvtOrder : d.worksOrder);
    // Home Selected Work stack: insert admin-added, reorder, hide/reveal
    var stack = document.querySelector(".work-list");
    if (stack) {
      (d.addedVideos || []).filter(function (v) {
        return v.page === "selected" && v.visible !== false && v.kind !== "visibility";
      }).forEach(function (v) {
        if (Array.from(stack.children).some(function (el) { return ytId(el) === v.id; })) return;
        var tpl = stack.children[0]; if (!tpl) return;
        var c = tpl.cloneNode(true);
        var a = c.querySelector("[data-youtube-url]") || c;
        a.setAttribute("data-youtube-url", "https://www.youtube.com/embed/" + v.id);
        var vid = c.querySelector("video");
        if (vid) {
          var img = document.createElement("img");
          img.src = "https://img.youtube.com/vi/" + v.id + "/maxresdefault.jpg";
          img.alt = v.title || "";
          img.style.cssText = "width:100%;height:auto;aspect-ratio:16/9;object-fit:cover;display:block;border-radius:12px";
          vid.replaceWith(img);
        }
        var heads = c.querySelectorAll("h5");
        if (heads.length) heads[heads.length - 1].textContent = v.title || "";
        stack.appendChild(c);
      });
      reorder(stack, Array.from(stack.children), d.selectedOrder, ytId);
      var selHidden = hiddenIds(d.addedVideos, "selected"), selDeleted = deletedIds(d.addedVideos, "selected");
      Array.from(stack.children).forEach(function (el) {
        if (selDeleted.includes(ytId(el))) el.remove();
        else if (selHidden.includes(ytId(el))) el.style.display = "none";
      });
    }
    // Partners marquee: rebuild every wrapper from the published admin
    // list. Each wrapper holds the same sequence repeated (3x in the
    // static HTML), so inserting/reordering single copies buried new
    // logos in the last repeat and left stale static copies in the
    // first repeats. Rebuilding makes every repeat identical to the
    // admin list: added logos appear in the first sequence, an uploaded
    // logo replaces the static file for the same slug, and logos absent
    // from partnersOrder (deleted in admin) do not show.
    var partnerEntries = {};
    (d.addedVideos || []).filter(function (v) { return v.page === "partners"; })
      .forEach(function (v) { partnerEntries[v.id] = v; });
    var partnerHidden = hiddenIds(d.addedVideos, "partners"),
        partnerDeleted = deletedIds(d.addedVideos, "partners");
    function partnerSlug(img) {
      return img.getAttribute("data-partner-id") ||
        (img.getAttribute("src") || "").split("/").pop().replace(".svg", "");
    }
    var partnerTpl = {};
    document.querySelectorAll("img[src*='assets/images/brand/']").forEach(function (img) {
      var slug = partnerSlug(img);
      if (!partnerTpl[slug]) partnerTpl[slug] = img;
    });
    var partnerOrder = [];
    (d.partnersOrder || []).forEach(function (id) {
      if (partnerOrder.includes(id)) return;
      if (partnerHidden.includes(id) || partnerDeleted.includes(id)) return;
      var e = partnerEntries[id];
      if ((e && e.logoUrl) || partnerTpl[id]) partnerOrder.push(id);
    });
    if (partnerOrder.length) {
      var wrappers = Array.from(document.querySelectorAll(".marquee-wrapper"))
        .filter(function (w) { return w.querySelector("img[src*='assets/images/brand/']"); });
      wrappers.forEach(function (w, wi) {
        var statics = Array.from(w.querySelectorAll("img[src*='assets/images/brand/']"));
        var unique = new Set(statics.map(partnerSlug)).size || 1;
        var repeats = Math.max(1, Math.round(statics.length / unique));
        var frag = document.createDocumentFragment();
        for (var r = 0; r < repeats; r++) {
          partnerOrder.forEach(function (id) {
            var e = partnerEntries[id], img;
            if (e && e.logoUrl) {
              img = document.createElement("img");
              img.src = e.logoUrl;
              img.alt = e.title || id;
              img.style.cssText = "height:120px;width:auto;max-width:456px;box-sizing:border-box;padding:40px 48px;object-fit:contain;border:none;display:inline-block";
            } else {
              img = partnerTpl[id].cloneNode(false);
            }
            img.setAttribute("data-partner-id", id);
            img.classList.remove("lazy-load");
            img.loading = "eager";
            img.decoding = "async";
            img.style.opacity = "1";
            if (wi > 0 || r > 0) { img.alt = ""; img.setAttribute("aria-hidden", "true"); }
            frag.appendChild(img);
          });
        }
        w.replaceChildren(frag);
      });
    }
    function setTestimonialPhoto(slide, v) {
      var wrap = slide.querySelector(".author-logo");
      if (!wrap) { wrap = document.createElement("div"); wrap.className = "author-logo"; slide.appendChild(wrap); }
      var img = wrap.querySelector("img");
      if (!img) { img = document.createElement("img"); wrap.appendChild(img); }
      img.src = v.photoUrl; img.alt = v.title || v.id; img.loading = "lazy"; img.decoding = "async";
      img.style.cssText = "height:75px;width:auto;max-width:280px;object-fit:contain;background:transparent;border:none;padding:0";
    }
    // Testimonials
    var tw = document.querySelector(".swiper-testimonial-premium .swiper-wrapper");
    if (tw) {
      (d.addedVideos || []).filter(function (v) {
        return v.page === "testimonials" && v.visible !== false && v.kind !== "visibility" && v.quote;
      }).forEach(function (v) {
        var existing = Array.from(tw.children).find(function (el) {
          var n = el.querySelector(".name"); return n && n.textContent.trim() === v.id;
        });
        if (existing) { if (v.photoUrl) setTestimonialPhoto(existing, v); return; }
        if (!tw.children[0]) return;
        var c = tw.children[0].cloneNode(true);
        var q = c.querySelector(".tes-text"); if (q) q.textContent = "\u201C" + v.quote + "\u201D";
        var n = c.querySelector(".name"); if (n) n.textContent = v.title || v.id;
        var r = c.querySelector(".designation"); if (r) r.textContent = v.role || "";
        if (v.photoUrl) setTestimonialPhoto(c, v);
        else { var logo = c.querySelector(".author-logo"); if (logo) logo.remove(); }
        tw.appendChild(c);
      });
      reorder(tw, Array.from(tw.children), d.testimonialsOrder, function (el) {
        var n = el.querySelector(".name"); return n ? n.textContent.trim() : "";
      });
      var tHidden = hiddenIds(d.addedVideos, "testimonials"), tDeleted = deletedIds(d.addedVideos, "testimonials");
      Array.from(tw.children).forEach(function (el) {
        var n = el.querySelector(".name");
        if (n && tDeleted.includes(n.textContent.trim())) el.remove();
        else if (n && tHidden.includes(n.textContent.trim())) el.style.display = "none";
      });
    }
  }).catch(function () { /* static fallback */ });
})();

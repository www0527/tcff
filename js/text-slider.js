document.addEventListener('DOMContentLoaded', function () {
    document.querySelectorAll('[data-text-slider]').forEach(function (slider) {
        var slides = Array.prototype.slice.call(slider.querySelectorAll('.text-slide'));
        if (slides.length < 2) return;

        var current = 0;

        var nav = document.createElement('div');
        nav.className = 'text-slider-nav';

        var prev = document.createElement('button');
        prev.type = 'button';
        prev.className = 'text-slider-arrow';
        prev.setAttribute('aria-label', '上一段');
        prev.textContent = '‹';

        var next = document.createElement('button');
        next.type = 'button';
        next.className = 'text-slider-arrow';
        next.setAttribute('aria-label', '下一段');
        next.textContent = '›';

        nav.appendChild(prev);
        nav.appendChild(next);
        slider.appendChild(nav);

        function show(index) {
            current = (index + slides.length) % slides.length;
            slides.forEach(function (slide, i) {
                slide.classList.toggle('is-active', i === current);
            });
        }

        prev.addEventListener('click', function () { show(current - 1); });
        next.addEventListener('click', function () { show(current + 1); });

        // 加上 js 標記後才隱藏非作用中的段落，無 JS 時全文仍可閱讀
        slider.classList.add('is-enhanced');
        show(0);
    });
});

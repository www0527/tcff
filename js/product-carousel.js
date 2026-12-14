document.addEventListener('DOMContentLoaded', function () {
    // 尋找頁面上所有的輪播圖容器
    const carousels = document.querySelectorAll('.product-carousel-container');

    carousels.forEach(function (carouselContainer) {
        const mainImage = carouselContainer.querySelector('.product-carousel-main img');
        const thumbnails = carouselContainer.querySelectorAll('.product-carousel-thumbs .thumb');

        // 縮圖只載小檔，hover／按下時先預載大圖，點擊切換時不必等下載
        const preloaded = {};
        function preloadFull(thumb) {
            const img = thumb.querySelector('img');
            const full = img && img.getAttribute('data-full');
            if (!full || preloaded[full]) return;
            preloaded[full] = true;
            new Image().src = full;
        }

        // 為每個縮圖添加點擊事件
        thumbnails.forEach(function (thumb) {
            thumb.addEventListener('pointerenter', function () { preloadFull(thumb); });
            thumb.addEventListener('pointerdown', function () { preloadFull(thumb); });
            thumb.addEventListener('click', function () {
                // 移除所有縮圖的 'active' class
                thumbnails.forEach(function (t) {
                    t.classList.remove('active');
                });

                // 為當前點擊的縮圖添加 'active' class
                this.classList.add('active');

                // 縮圖載小檔，主圖改讀 data-full 的大檔
                const thumbImg = this.querySelector('img');
                const newImageSrc = thumbImg.getAttribute('data-full') || thumbImg.getAttribute('src');
                mainImage.setAttribute('src', newImageSrc);
            });
        });

        // 預設選中第一個縮圖
        if (thumbnails.length > 0) {
            thumbnails[0].classList.add('active');
        }
    });
});


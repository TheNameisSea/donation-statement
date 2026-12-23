// Photographs from Vietnamese charity coverage. Campaign records are fictional.
const vietnamPhotos = {
  "flood": {
    "url": "https://cdn2.tuoitre.vn/471584752817336320/2025/10/29/base64-17617068790981290770845.jpeg",
    "source": "https://tuoitre.vn/bao-tuoi-tre-cung-ban-doc-cuu-tro-khan-cap-ba-con-vung-ron-lu-mien-trung-20251029085105351.htm",
    "credit": "Tuổi Trẻ",
    "alt": "Trao nhu yếu phẩm cho người dân vùng lũ miền Trung"
  },
  "coats": {
    "url": "https://cdn.tuoitre.vn/2022/12/24/dn-ao-am-new-1671847642187682791783.jpg",
    "source": "https://tuoitre.vn/cong-ao-am-len-non-cho-tre-20221224091213881.htm",
    "credit": "Tuổi Trẻ",
    "alt": "Tình nguyện viên trao áo ấm cho trẻ em vùng cao"
  },
  "bridge": {
    "url": "https://cdn2.tuoitre.vn/zoom/700_390/471584752817336320/2024/12/11/z6120176947292f24a6689b1323693fa811489bf8b812c-17339132347611824816404-0-0-565-1080-crop-1733913335371456982603.jpg",
    "source": "https://tuoitre.vn/khanh-thanh-chiec-cau-noi-nhip-tri-thuc-tai-cao-bang-20241211112752997.htm",
    "credit": "Tuổi Trẻ",
    "alt": "Khánh thành cầu dân sinh Nộc Soa 2 tại Cao Bằng"
  },
  "meals": {
    "url": "https://cdn2.tuoitre.vn/471584752817336320/2026/3/30/anh-3-bep-an-read-only-1774841840285280359731.jpg",
    "source": "https://tuoitre.vn/an-com-mien-phi-giua-vuon-cay-trong-benh-vien-20260330104318006.htm",
    "credit": "Tuổi Trẻ",
    "alt": "Chuẩn bị suất cơm miễn phí tại bệnh viện ở TP.HCM"
  },
  "school": {
    "url": "https://file.hstatic.net/200000676145/article/05032025_972936e044b34171bbf7ab9341a730e1.jpg",
    "source": "https://www.mipec.com.vn/blogs/tin-tuc/mipec-chap-canh-uoc-mo-tre-em-vung-cao-ha-giang-2",
    "credit": "MIPEC",
    "alt": "Khánh thành lớp học tại điểm trường Cờ Cải, Hà Giang"
  },
  "books": {
    "url": "https://media-cdn-v2.laodong.vn/Storage/NewsPortal/2023/4/25/1184442/Tu-Sach-Bo-Cau-Trang.jpg",
    "source": "https://flytoskycharity.vn/tin-tuc/tin-tuc-su-kien/trao-gui-yeu-thuong-toi-tre-em-kho-khan-vung-cao-qua-nhung-cuon-sach-1167.html",
    "credit": "Fly To Sky",
    "alt": "Tủ sách Bồ câu trắng cho học sinh vùng cao"
  },
  "cancer": {
    "url": "https://cdn2.tuoitre.vn/471584752817336320/2025/5/30/base64-1748585308673515664789.jpeg",
    "source": "https://tuoitre.vn/lan-dau-duoc-tang-do-choi-yeu-thich-benh-nhi-ung-thu-cuoi-tit-mat-20250530140920283.htm",
    "credit": "Tuổi Trẻ",
    "alt": "Tặng quà cho bệnh nhi ung thư tại Việt Nam"
  },
  "winter1": {
    "url": "https://file.huengaynay.vn/data2/image/fckeditor/upload/2019/20190927/images/trao%20qua.jpg",
    "source": "https://huengaynay.vn/ban-doc/nhip-cau-va-tam-long/trao-qua-mua-dong-cho-cac-truong-hop-kho-khan-o-nam-dong-77904.html",
    "credit": "Huế Ngày Nay",
    "alt": "Trao chăn ấm cho người cao tuổi ở Nam Đông"
  },
  "winter2": {
    "url": "https://cdn.baolaocai.vn/images/840aa109b91a11e731184bfbdd7dc6817221578bacd75f4903ac591d76ee259c9af8ee15b3372d9a3e7b708a8b97435571f78abed1ba2839881d5c98b3e37d73a0653c76d3d915076acb7f239188a207211828f55aa57b7e44905839ba2955a1/z7412804322235-ccb36124a444f354f767901d024c729a-1729.jpg.webp",
    "source": "https://baolaocai.vn/chuong-trinh-thien-nguyen-chan-am-mua-dong-lan-toa-hoi-am-ket-noi-yeu-thuong-tai-xa-nam-co-post890994.html",
    "credit": "Báo Lào Cai",
    "alt": "Trao chăn ấm tại xã Nậm Có"
  },
  "winter3": {
    "url": "https://cdn.baolaocai.vn/images/840aa109b91a11e731184bfbdd7dc6817221578bacd75f4903ac591d76ee259c4bd393a02b770f7449819722416ef02d7c0fff849b0be5d31a081ed50fb96c4771ee85cd684cb9042754573bc22a291320d3423f0fcc2c1921aff25c359f2ee4/z7412869417393-3af88134315f0f3a50f911928d15cce8-439.jpg.webp",
    "source": "https://baolaocai.vn/chuong-trinh-thien-nguyen-chan-am-mua-dong-lan-toa-hoi-am-ket-noi-yeu-thuong-tai-xa-nam-co-post890994.html",
    "credit": "Báo Lào Cai",
    "alt": "Thăm hỏi và tặng quà mùa đông cho người dân"
  },
  "scholarship": {
    "url": "https://intech-group.vn/uploads/baiviet/chu-tich-intech-group-trao-hoc-bong-va-tang-qua-cho-hoc-sinh-tai-truong-ptdtbt-tieu-hoc-va-thcs-ta-lung-1742526702-hakwm.jpg",
    "source": "https://intech-group.vn/chu-tich-intech-group-trao-hoc-bong-va-tang-qua-cho-hoc-sinh-tai-truong-ptdtbt-tieu-hoc-va-thcs-ta-lung-bv1084.htm",
    "credit": "Intech Group",
    "alt": "Trao học bổng và quà cho học sinh ở Hà Giang"
  },
  "water": {
    "url": "https://images.baodantoc.vn/uploads/2020/12/28/root41/1%20%2847%29.JPG",
    "source": "https://dantocphattrien.vietnamnet.vn/mang-nuoc-ve-mien-da-khat-1609134830603.htm",
    "credit": "Báo Dân tộc và Phát triển",
    "alt": "Trao bồn chứa nước cho người dân Hà Giang"
  },
  "girl": {
    "url": "https://cdn.giaoducthoidai.vn/images/e68bd0ae7e0a4d2e84e451c6db68f2d4803eb7bb74764c73c59fe9138cd5e676c1f0e3b71dc41e10db3e6271665ac06e0b770e4b667e899d2e3825898c656c586b2cf1721f9782fcf472a21c180aca34/vungcao-4-7645.jpg.webp",
    "source": "https://giaoducthoidai.vn/lan-toa-y-nghia-cua-hanh-trinh-ao-am-mua-dong-cho-tre-vung-cao-post622907.html",
    "credit": "Giáo dục và Thời đại",
    "alt": "Bé gái vùng cao được tặng áo ấm"
  },
  "children": {
    "url": "https://cdn.tuoitre.vn/2022/12/24/ka-ao-am-mua-dong-16718475637791868198576.jpg",
    "source": "https://tuoitre.vn/cong-ao-am-len-non-cho-tre-20221224091213881.htm",
    "credit": "Tuổi Trẻ",
    "alt": "Trẻ em vùng cao nhận áo ấm"
  }
}

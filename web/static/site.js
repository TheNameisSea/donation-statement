let causes = []
let csrfToken
const deskRoutes = {
  admin: ['Quản trị hệ thống', adminPage, 'ADMIN'],
  auditor: ['Kiểm toán', auditPage, 'AUDITOR'],
  me: ['Tài khoản của tôi', personalPage, 'LOGIN'],
  manage: ['Điều hành chiến dịch', managePage, 'LOGIN'],
  explain: ['Giải trình khoản chi', outflowPage, 'LOGIN'],
  outflow: ['Chi tiết khoản chi', outflowPage, 'LOGIN'],
  reports: ['Báo cáo dòng tiền', reportsPage, 'LOGIN'],
  lookup: ['Tra cứu khoản ủng hộ', lookupPage],
  trace: ['Theo dõi dòng tiền', tracePage],
  payment: ['Thanh toán VietQR', paymentPage, 'LOGIN']
}

// Campaign IDs from db/seed/02_sample_entities.sql.
const campaignPhotos = {
  1: 'flood', 2: 'coats', 3: 'bridge', 4: 'meals', 5: 'school',
  6: 'books', 7: 'cancer', 8: 'winter1', 9: 'winter2', 10: 'winter3',
  11: 'scholarship', 12: 'water', 13: 'winter2', 14: 'girl'
}
const photos = {
  home: 'coats', about: 'flood', cause: 'coats', donate: 'children',
  privacy: 'meals', accredit: 'children', blog: 'scholarship', team: 'winter2',
  sisters: 'children', volunteer: 'flood', work: 'coats', trust: 'meals'
}
function photoKey(name) {
  const key = photos[name] || name
  return Object.hasOwn(vietnamPhotos, key) ? key : 'coats'
}
function photoStyle(name) {
  const key = photoKey(name)
  return `--photo:url('${vietnamPhotos[key].url}'); --fallback:url('/static/images/vn-${key}.webp')`
}
function photoCredit(name) {
  const photo = vietnamPhotos[photoKey(name)]
  return `<small class="photo-credit">Nguồn ảnh · <a href="${photo.source}" target="_blank" rel="noopener noreferrer">${photo.credit}</a></small>`
}

function escapeHtml(value) {
  const text = document.createElement('span')
  text.textContent = value ?? ''
  return text.innerHTML.replaceAll('"', '&quot;').replaceAll("'", '&#39;')
}

async function requestJson(url, options) {
  let response, data
  try {
    response = await fetch(url, options)
    data = await response.json()
  } catch {
    throw new Error('Không thể kết nối với máy chủ. Vui lòng thử lại.')
  }
  if (response.status === 401 && currentUser) location.reload()
  if (!response.ok) throw new Error(data.error || 'Không thể tải dữ liệu chiến dịch. Vui lòng thử lại.')
  return data
}

const main = document.querySelector('main')
const menu = document.querySelector('#menu')
function picture(name, alt = '', loading = 'lazy') {
  const key = photoKey(name)
  const photo = vietnamPhotos[key]
  return `<img loading="${loading}" src="${photo.url}" data-fallback="vn-${key}"
    referrerpolicy="no-referrer" alt="${alt || photo.alt}">`
}
document.addEventListener('error', event => {
  const image = event.target
  if (image instanceof HTMLImageElement && image.dataset.fallback) {
    image.src = `static/images/${image.dataset.fallback}.webp`
    delete image.dataset.fallback
  }
}, true)
const button = (route, label, style = '') => `<a class="button ${style}" href="#${route}">${label}</a>`
const banner = (name, title) => `<div class="banner" style="${photoStyle(name)}">
  <h1>${title}</h1></div>`
const heading = (title, text) => `<div class="heading"><h2>${title}</h2><p>${text}</p></div>`
const actions = `<section class="wrap actions">
  <div>Khởi tạo<br>chiến dịch của bạn ${button('request','Mở chiến dịch')}</div>
  <div>Hành trình xóa đói giảm nghèo<br>bắt đầu từ đây ${button('donate','Ủng hộ','outline')}</div>
</section>`

function progress(cause) {
  if (!cause.target) return `<b>${money(cause.donations)} đã quyên góp</b>`
  const percent = Math.round(Number(cause.donations) * 100 / Number(cause.target))
  return `<progress value="${Math.min(percent, 100)}" max="100" aria-label="Tiến độ quyên góp"></progress>
    <div class="row"><b>${percent}% đã quyên góp</b><span>Mục tiêu ${money(cause.target)}</span></div>`
}

function donationLink(cause, style = '') {
  if (cause.collecting) return button('donate/' + cause.id, 'Ủng hộ', style)
  return `<span>${cause.phase}</span>`
}

function cards(items=causes) {
  return items.map(cause => `<article>
    <a href="#cause/${cause.id}">${picture(cause.photo)}<h3>${escapeHtml(cause.title)}</h3></a>
    <p>${escapeHtml(cause.description)}</p>${progress(cause)}
    <div class="row">${donationLink(cause, 'outline')}${button('cause/'+cause.id,'Xem chi tiết','outline')}</div>
  </article>`).join('') || '<p>Chưa có chiến dịch công khai.</p>'
}
function causeList() {
  return `<section class="wrap">${heading('Chiến dịch','Tìm chiến dịch mà bạn quan tâm.')}
    <div class="grid">${cards()}</div></section>`
}

function campaignDirectory() {
  const form = main.querySelector('.tools')
  const filters = new URLSearchParams(location.hash.split('?')[1])
  for (const [key,value] of filters) {
    const field = form.elements.namedItem(key)
    if (field instanceof HTMLInputElement || field instanceof HTMLSelectElement) field.value = value
  }
  function show(page) {
    const data = new FormData(form)
    const term = data.get('q').trim().toLowerCase()
    const items = causes.filter(cause =>
      [cause.title,cause.owner,cause.description].join(' ').toLowerCase().includes(term) &&
      (!data.get('status') || cause.status === data.get('status')) &&
      (!data.get('type') || cause.owner_type === data.get('type')) &&
      (!data.get('flag') || Boolean(cause.open_flag_count) === (data.get('flag') === 'yes')))
    if (data.get('sort') === 'name') items.sort((a,b) => a.title.localeCompare(b.title,'vi'))
    if (data.get('sort') === 'raised') items.sort((a,b) => b.donations - a.donations)
    if (data.get('sort') === 'newest') items.sort((a,b) => b.start_date.localeCompare(a.start_date))
    const params = new URLSearchParams(data)
    params.set('page',page)
    history.replaceState(null,'','#causes?' + params)
    main.querySelector('.grid').innerHTML = cards(items.slice(page*20,page*20+20))
    const pager = main.querySelector('.pager')
    pager.replaceChildren()
    if (page) pager.append(actionButton('← Trước', () => show(page-1)))
    if ((page+1)*20 < items.length) pager.append(actionButton('Sau →', () => show(page+1)))
  }
  form.oninput = () => show(0)
  form.onsubmit = event => event.preventDefault()
  show(Math.max(0,parseInt(filters.get('page'),10) || 0))
}
function options(field) {
  return [...new Set(causes.map(c => c[field]))].map(value => `<option>${escapeHtml(value)}</option>`).join('')
}
function home() {
  return `<div class="hero" style="${photoStyle('home')}">
    <h1>CHUNG TAY <span>ĐỔI THAY</span><br>VÌ THẾ GIỚI TỐT ĐẸP HƠN</h1>
    <a href="#lookup" class="check-link">Tra cứu khoản ủng hộ →</a>
    <div class="finder">
      <form id="filters">
        <select aria-label="Đơn vị tổ chức" name="owner"><option value="">Đơn vị tổ chức</option>${options('owner')}</select>
        <select aria-label="Giai đoạn" name="phase"><option value="">Giai đoạn</option>${options('phase')}</select>
        <select aria-label="Tiến độ quyên góp" name="funding"><option value="">Tiến độ</option>${options('funding')}</select>
        <input type="search" placeholder="Tìm kiếm…" aria-label="Tìm kiếm chiến dịch">
      </form>
      <div class="results">Kết quả</div>
      <div id="tiles" aria-live="polite"></div>
    </div>
    <button id="more">Xem thêm</button>
  </div>
  ${actions}${causeList()}
  <section class="story">
    ${picture('volunteer')}<div><h3>Câu chuyện của chúng tôi</h3><b>Chúng tôi là ai?</b><p>Chúng tôi kết nối các nhà tổ chức thiện nguyện tại địa phương với những người muốn chung tay hỗ trợ.</p>${button('about','Tìm hiểu thêm')}</div>
    <div><h3>Câu chuyện của chúng tôi</h3><b>Vì sao chọn chúng tôi?</b><p>Theo dõi từng chiến dịch từ khoản ủng hộ đầu tiên đến những dự án được tài trợ.</p>${button('about','Tìm hiểu thêm','outline')}</div>${picture('team')}
  </section>
  <section class="wrap split"><div><h2>Cách chúng tôi hoạt động</h2>
    <h3>Xác minh chiến dịch</h3><p>Kiểm tra thông tin nhà tổ chức và tài khoản ngân hàng riêng của chiến dịch.</p>
    <h3>Ủng hộ dự án</h3><p>Chọn chiến dịch và xem số tiền đã quyên góp.</p>
    <h3>Theo dõi dòng tiền</h3><p>Xem các khoản chi và chứng từ do nhà tổ chức công khai.</p></div>${picture('work')}</section>
  <section class="wrap">
    <h2 class="heading"><a href="#blog">Tin tức</a></h2>
    <div class="grid news-preview">${newsItems(3)}</div>
  </section>`
}
function setupSearch() {
  const form = document.querySelector('#filters')
  const more = document.querySelector('#more')
  let expanded = false
  function update() {
    const fold = text => text.toLowerCase().normalize('NFD').replace(/\p{M}/gu, '').replaceAll('đ','d')
    const query = fold(form.querySelector('input').value.trim())
    const filters = [...form.querySelectorAll('select')]
    const matches = causes.filter(cause =>
      filters.every(select => !select.value || cause[select.name] === select.value)
      && fold([cause.title, cause.description, cause.owner].join(' ')).includes(query)
    )
    const visible = expanded ? matches : matches.slice(0, 4)
    document.querySelector('#tiles').innerHTML = visible.map(cause =>
      `<a href="#cause/${cause.id}">${picture(cause.photo, '', 'eager')}<span>${escapeHtml(cause.title)}</span></a>`
    ).join('') || '<p>Không tìm thấy chiến dịch phù hợp. Hãy thử bộ lọc khác.</p>'
    more.textContent = expanded ? 'Thu gọn' : 'Xem thêm'
    more.hidden = matches.length <= 4
  }
  form.oninput = () => { expanded = false; update() }
  form.onsubmit = event => { event.preventDefault(); expanded = true; update() }
  more.onclick = () => { expanded = !expanded; update() }
  update()
}

function details(id) {
  const c = causes.find(item => item.id === id)
  if (!c) return banner('cause','Không tìm thấy chiến dịch') + causeList()
  return banner('cause','Chi tiết chiến dịch') + `<section class="wrap columns">
    <div>${picture(c.photo)}<h2>${escapeHtml(c.title)}</h2>
    <p>${escapeHtml(c.owner)}</p>${campaignDates(c)}
    ${progress(c)}<p>${escapeHtml(c.description)}${photoCredit(c.photo)}</p>${donationLink(c)}
    <div id="transparency" class="desk"></div>
    <h3>Sao kê chiến dịch</h3>
    <div class="entry row">Tổng tiền nhận <b>+${money(c.incoming)}</b></div>
    <div class="entry row">Tổng tiền chi <b>−${money(c.outgoing)}</b></div>
    <div class="entry row">Trong đó đã hoàn <b>${money(c.refunded || 0)}</b></div>
    <div class="entry row">Số dư <b>${money(c.balance)}</b></div>
    <h3>Giao dịch</h3><div id="statement-tools" class="desk"></div><div id="transactions" aria-live="polite"></div></div>
    <aside><h3>Các chiến dịch khác</h3>${causes.filter(item => item.id !== id).map(item =>
      `<a href="#cause/${item.id}">${escapeHtml(item.title)} →</a>`).join('')}</aside>
  </section>`
}

function statementEntry(entry) {
  if (!entry.txn_type) {
    return `<div class="entry row"><div>${publicDonor(entry.donor)}</div><b>${money(entry.amount)}</b></div>`
  }
  let status = ''
  if (entry.txn_type === 'OUTFLOW') {
    status = entry.is_fully_explained
      ? '<span class="status" data-state="APPROVED">Đã giải trình</span>'
      : '<span class="status">Chưa giải trình đầy đủ</span>'
    if (isReviewer()) status += linkTo('outflow/' + entry.txn_id, 'Xem chi tiết')
  }
  const donor = entry.donor ? ' · ' + publicDonor(entry.donor) : ''
  return `<div class="entry row">
    <div>#${entry.txn_id} · ${transactionNames[entry.txn_type]}${donor} ${status}
    <br><small>${entry.occurred}</small></div>
    <b>${entry.direction === 'IN' ? '+' : '−'}${money(entry.amount)}</b></div>`
}

async function showStatement(id, page) {
  const panel = document.querySelector('#transactions')
  const params = statementParams().toString()
  const query = `/api/campaigns/${id}/statement?page=${page}&${params}`
  panel.dataset.query = query
  panel.textContent = 'Đang tải giao dịch…'
  try {
    const data = await requestJson(query)
    if (panel.dataset.query !== query) return
    panel.innerHTML = data.entries.map(statementEntry).join('') || '<p>Chưa có giao dịch nào được ghi nhận.</p>'
    const controls = document.createElement('div')
    controls.className = 'row'
    for (const [label, target] of [['Mới hơn', page - 1], ['Cũ hơn', page + 1]]) {
      if (target < 1 || (target > page && !data.more)) continue
      const link = document.createElement('button')
      link.className = 'button outline'
      link.textContent = label
      link.onclick = () => {
        panel.scrollIntoView()
        showStatement(id, target)
      }
      controls.append(link)
    }
    panel.append(controls)
  } catch (error) {
    if (panel.dataset.query === query) panel.textContent = error.message
  }
}

function donation(id) {
  const eligible = causes.filter(item => item.collecting)
  const c = id === undefined ? eligible[0] : eligible.find(item => item.id === id)
  if (!c) return banner('donate','Chiến dịch chưa mở quyên góp') + causeList()
  return banner('donate','Ủng hộ thiện nguyện') + `<section class="wrap split">
    ${picture(c.photo)}
    <div><small>BẠN ĐANG ỦNG HỘ CHIẾN DỊCH</small><h2>${escapeHtml(c.title)}</h2><p>${escapeHtml(c.description)}</p>${progress(c)}</div>
  </section><form class="wrap split" id="donation" method="post">
    <aside><h3>Chọn số tiền ủng hộ</h3>
      <div class="amounts">${[100000,200000,500000].map(amount => `<button type="button" data-amount="${amount}">${money(amount)}</button>`).join('')}</div>
      <label>Số tiền (VNĐ)<input name="amount" type="number" required min="1" max="999999999999999" value="100000"></label>
      <label>Chiến dịch<select id="choice">${eligible.map(item => `<option value="${item.id}" ${c.id===item.id?'selected':''}>${escapeHtml(item.title)}</option>`).join('')}</select></label>
    </aside>
    <div><h3>Người ủng hộ</h3>
      <p>${escapeHtml(currentUser.name)}</p>
      <label><input type="checkbox" name="anonymous"> Ủng hộ ẩn danh</label>
      <p>Tạo mã tham chiếu thanh toán trong bản thử nghiệm. Số dư chỉ cập nhật khi ngân hàng xác nhận giao dịch.</p>
      <button class="button">Tạo yêu cầu ủng hộ</button><output></output>
    </div></form>`
}

function setupDonation(form) {
  const choice = form.querySelector('#choice')
  choice.onchange = () => location.hash = 'donate/' + choice.value
  form.querySelectorAll('[data-amount]').forEach(button => {
    button.onclick = () => form.elements.amount.value = button.dataset.amount
  })
  form.onsubmit = async event => {
    event.preventDefault()
    const id = choice.value
    const fields = new FormData(form)
    const submit = form.querySelector('.button')
    submit.disabled = true
    choice.disabled = true
    const output = form.querySelector('output')
    output.textContent = 'Đang tạo yêu cầu ủng hộ…'
    try {
      const data = await requestJson(`/api/campaigns/${id}/intents`, {
        method: 'POST', headers: {'X-CSRFToken': csrfToken}, body: fields
      })
      if (form.isConnected) location.hash = 'payment/' + data.intent_id
    } catch (error) {
      output.textContent = error.message
      submit.disabled = false
      choice.disabled = false
    }
  }
}

function campaignDates(cause) {
  const opening = cause.start_date.split('-').reverse().join('/')
  return `<div class="campaign-dates">
    <span>Ngày mở quỹ <time datetime="${cause.start_date}">${opening}</time></span>
    <span>Ngày đóng quỹ <time datetime="${cause.deadline.split('/').reverse().join('-')}">${cause.deadline}</time></span>
  </div>`
}

function newsItems(limit) {
  const latest = causes.filter(cause => cause.has_opened)
    .sort((a, b) => b.start_date.localeCompare(a.start_date) || b.id - a.id)
    .slice(0, limit)
  return latest.map(cause => `<article>
    <a href="#cause/${cause.id}">${picture(cause.photo)}</a>
    <div>
      <h3><a href="#cause/${cause.id}">${escapeHtml(cause.title)}</a></h3>
      ${campaignDates(cause)}
      <p>${escapeHtml(cause.description)}</p>
      ${button('cause/' + cause.id, 'Xem chi tiết', 'outline')}
    </div>
  </article>`).join('') || '<p>Chưa có chiến dịch nào.</p>'
}

function blog() {
  return banner('blog', 'Tin tức') + `<section class="wrap news">
    ${newsItems(5)}
    ${button('causes', 'Xem thêm')}
  </section>`
}
const pages = {
  home, cause: details, causes: () => `<section class="wrap desk"><h1>Chiến dịch</h1>
    <form class="tools">${textField('q','Tìm kiếm','search','',false)}
    ${choose('status','Trạng thái',[['','Tất cả'],'ACTIVE','CLOSED','CANCELLED'])}
    ${choose('type','Chủ quỹ',[['','Tất cả'],['PERSON','Cá nhân'],['ORGANIZATION','Tổ chức']])}
    ${choose('flag','Cảnh báo',[['','Tất cả'],['yes','Có'],['no','Không']])}
    ${choose('sort','Sắp xếp',[['newest','Mới nhất'],['raised','Tiền nhận'],['name','Tên']])}</form>
    <div class="grid"></div><div class="pager"></div></section>`,
  donate: donation, request: campaignRequestPage, blog,
  about: () => banner('about','Giới thiệu') + `<section class="wrap split">${picture('sisters')}
    <div><small>Nơi mọi thứ bắt đầu</small><h2>Chúng tôi là ai?</h2><p>Sao kê thiện nguyện bắt đầu từ một câu hỏi của những người ủng hộ tại Việt Nam. Sau khi chuyển khoản, làm thế nào để biết số tiền của mình đã được sử dụng vào việc gì?</p>
    <h3>Sứ mệnh của chúng tôi</h3><p>Cung cấp cho cộng đồng bản ghi công khai về các khoản ủng hộ, khoản chi và quyết định của mỗi chiến dịch.</p></div></section>
    <section class="wrap split"><div><h2>Giá trị của chúng tôi</h2><h3>Trách nhiệm giải trình</h3><p>Mỗi khoản chi cần có giải trình và chứng từ.</p>
    <h3>Quyền riêng tư</h3><p>Người ủng hộ có thể lựa chọn có công khai tên của mình hay không.</p></div>${picture('team')}</section>${actions}`,
  privacy: () => banner('privacy','Chính sách quyền riêng tư') + `<section class="wrap split">${picture('trust')}
    <div><h2>Quyền riêng tư của bạn</h2><p>Bản thử nghiệm sử dụng dữ liệu chiến dịch giả định. Hệ thống lưu thông tin tài khoản, yêu cầu ủng hộ và đề xuất mở chiến dịch trong MySQL. Khi bạn chọn ủng hộ ẩn danh, tên hiển thị của bạn được ẩn trên sao kê công khai. Biểu mẫu liên hệ chỉ được xử lý trong trình duyệt.</p>
    <h3>Liên kết bên ngoài</h3><p>Ảnh minh họa được lấy từ các bài viết về hoạt động thiện nguyện thực tế tại Việt Nam. Người và tổ chức trong ảnh không đại diện cho các chiến dịch giả định. Trang chi tiết chiến dịch có liên kết đến bài viết gốc. Các liên kết mạng xã hội dẫn đến những trang web có chính sách quyền riêng tư riêng.</p></div></section>`
}
function render() {
  document.querySelector('dialog')?.remove()
  const path = location.hash.slice(1).split('?')[0]
  const [route,index] = path.split('/')
  const contact = document.querySelector('#contact')
  if (Object.hasOwn(deskRoutes, route) && (route !== 'reports' || isReviewer())) {
    contact.hidden = true
    document.querySelectorAll('nav a').forEach(a => a.classList.toggle('current',a.hash === '#' + route))
    openDesk(route, index)
    return
  }
  if (route === 'contact' && main.childElementCount && !contact.hidden) {
    document.querySelector('#contact').scrollIntoView()
    return
  }
  if (route === 'accredit') {
    location.replace('#request')
    return
  }
  const auth = route === 'login' || route === 'register'
  const destination = path.match(/^(?:(?:login|register)\/)?(request|donate(?:\/\d+)?)$/)?.[1] || ''
  if (!currentUser && (route === 'request' || route === 'donate')) {
    location.replace('#login/' + (destination || route))
    return
  }
  if (auth && currentUser) {
    location.replace('#' + (destination || 'home'))
    return
  }
  const suffix = auth && destination ? '/' + destination : ''
  document.querySelectorAll('#account > a').forEach(link => {
    link.setAttribute('href', link.hash.split('/')[0] + suffix)
  })
  contact.hidden = auth || route === 'request'
  const page = auth || Object.hasOwn(pages,route) ? route : 'home'
  const id = index === undefined ? undefined : Number(index)
  main.innerHTML = auth ? authPage(page === 'register', destination) : pages[page](id)
  document.title = (page === 'home' ? 'Trang chủ' : main.querySelector('h1').textContent) + ' | Sao kê thiện nguyện'
  document.querySelectorAll('nav a').forEach(a => {
    a.classList.toggle('current',a.hash === '#' + (page === 'cause' ? 'causes' : page))
  })
  if (page === 'home') setupSearch()
  if (page === 'causes') campaignDirectory()
  if (auth) setupAuth(page === 'register', destination)
  if (page === 'request') setupCampaignRequest()
  if (page === 'cause' && main.querySelector('#transactions')) setupTransparency(id, path.split('/')[2])
  if (page === 'donate' && main.querySelector('#donation')) setupDonation(main.querySelector('#donation'))
  if (route === 'contact') document.querySelector('#contact').scrollIntoView()
  else window.scrollTo(0,0)
}
menu.onclick = () => menu.setAttribute('aria-expanded', menu.getAttribute('aria-expanded') !== 'true')
document.querySelector('nav').onclick = event => {
  if (event.target.closest('a')) menu.setAttribute('aria-expanded','false')
}
// Localize the browser's built-in validation messages, including on dynamic forms.
document.addEventListener('invalid', event => {
  const field = event.target
  const validity = field.validity
  let message = 'Vui lòng kiểm tra lại thông tin đã nhập.'
  if (validity.valueMissing) message = 'Vui lòng điền thông tin này.'
  else if (validity.typeMismatch && field.type === 'email') message = 'Vui lòng nhập địa chỉ email hợp lệ.'
  else if (validity.typeMismatch && field.type === 'url') message = 'Vui lòng nhập đường dẫn hợp lệ.'
  else if (validity.badInput) message = 'Vui lòng nhập một số hợp lệ.'
  else if (validity.rangeUnderflow) message = 'Giá trị tối thiểu là ' + field.min + '.'
  else if (validity.rangeOverflow) message = 'Giá trị tối đa là ' + field.max + '.'
  else if (validity.stepMismatch) message = 'Vui lòng nhập số nguyên.'
  else if (validity.tooShort) message = 'Vui lòng nhập ít nhất ' + field.minLength + ' ký tự.'
  else if (validity.tooLong) message = 'Vui lòng nhập tối đa ' + field.maxLength + ' ký tự.'
  field.setCustomValidity(message)
}, true)

document.addEventListener('input', event => {
  if (typeof event.target.setCustomValidity === 'function') event.target.setCustomValidity('')
})
document.addEventListener('change', event => {
  if (typeof event.target.setCustomValidity === 'function') event.target.setCustomValidity('')
})

document.querySelector('#message').onsubmit = event => {
  event.preventDefault()
  event.target.reset()
  event.target.querySelector('output').textContent = 'Hoàn tất thử nghiệm. Tin nhắn của bạn chưa được gửi.'
}
async function refreshCampaigns() {
    const data = await requestJson('/api/campaigns')
    setAccount(data)
    causes = data.campaigns.map(cause => {
      let phase = statusNames[cause.status] || 'Chưa xác định'
      if (cause.status === 'ACTIVE') phase = cause.collecting ? 'Đang quyên góp' : 'Ngoài đợt quyên góp'
      let funding = 'Chưa đặt mục tiêu'
      if (cause.target) funding = BigInt(cause.donations) >= BigInt(cause.target) ? 'Đạt mục tiêu' : 'Chưa đạt mục tiêu'
      return {...cause, phase, funding, photo: campaignPhotos[cause.id] || 'coats'}
    })
}
async function start() {
  if (location.protocol === 'file:') {
    main.innerHTML = '<section class="wrap"><h2>Sao kê thiện nguyện</h2><a class="button" href="http://127.0.0.1:5000/">Mở trang web kết nối cơ sở dữ liệu</a></section>'
    return
  }
  main.textContent = 'Đang tải chiến dịch…'
  try {
    await refreshCampaigns()
  } catch {
    main.innerHTML = '<section class="wrap"><h2>Chưa thể tải chiến dịch</h2><p>Vui lòng kiểm tra kết nối với Flask và MySQL.</p><button class="button">Thử lại</button></section>'
    main.querySelector('button').onclick = start
    return
  }
  document.querySelector('#urgent').innerHTML = causes.filter(c => c.collecting).slice(0,3).map(c =>
    `<a href="#cause/${c.id}">${picture(c.photo)}${escapeHtml(c.title)}</a>`).join('')
  window.addEventListener('hashchange',render)
  render()
}
start()

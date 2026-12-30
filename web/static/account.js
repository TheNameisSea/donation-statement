let currentUser = null
const isReviewer = () => ['ADMIN', 'AUDITOR'].includes(currentUser?.role)

function postForm(url, form) {
  return requestJson(url, {
    method: 'POST',
    headers: {'X-CSRFToken': csrfToken},
    body: form ? new FormData(form) : null
  })
}

function setAccount(data) {
  currentUser = data.user
  document.querySelector('#links a[href="#reports"]')?.remove()
  if (isReviewer()) {
    document.querySelector('#links').insertAdjacentHTML('beforeend', '<a href="#reports">Báo cáo</a>')
  }
  csrfToken = data.csrf
  const account = document.querySelector('#account')
  if (!currentUser) {
    account.innerHTML = `<a href="#login">Đăng nhập</a><a class="signup" href="#register">Đăng ký</a>`
    return
  }
  const name = escapeHtml(currentUser.name)
  account.innerHTML = `<details>
    <summary><span class="avatar">${escapeHtml(currentUser.name.charAt(0).toUpperCase())}</span>
      <span class="username">${name}</span></summary>
    <div class="account-menu">
      <strong>${name}</strong><span>${escapeHtml(currentUser.email)}</span>
      ${currentUser.role === 'ADMIN' ? '<a href="#admin">Quản trị hệ thống</a>' : ''}
      ${currentUser.role === 'AUDITOR' ? '<a href="#auditor">Kiểm toán</a>' : ''}
      <a href="#me">Ủng hộ của tôi</a>
      <a href="#me/kyc">Xác minh danh tính</a>
      ${canManage() ? '<a href="#me/campaigns">Quản lý chiến dịch</a><a href="#me/organizations">Tổ chức</a>' : ''}
      <a href="#request">Yêu cầu mở chiến dịch</a>
      <button type="button" class="logout">Đăng xuất</button>
      <output role="alert"></output>
    </div>
  </details>`
  const logout = account.querySelector('.logout')
  logout.onclick = async () => {
    logout.disabled = true
    try {
      setAccount(await postForm('/api/logout'))
      location.replace('#home')
    } catch (error) {
      account.querySelector('output').textContent = error.message
      logout.disabled = false
    }
  }
}

document.addEventListener('click', event => {
  const details = document.querySelector('#account details[open]')
  if (details && (!details.contains(event.target) || event.target.closest('a'))) details.open = false
})

function authPage(register, destination) {
  const title = register ? 'Đăng ký' : 'Đăng nhập'
  const suffix = destination ? '/' + destination : ''
  let prompt = 'Chào mừng bạn đến với Sao kê thiện nguyện.'
  if (destination === 'request') prompt = 'Đăng nhập để gửi yêu cầu mở chiến dịch và theo dõi kết quả.'
  if (destination.startsWith('donate')) prompt = 'Đăng nhập để tiếp tục ủng hộ chiến dịch.'
  if (register) prompt = 'Tạo tài khoản để ủng hộ và đề xuất chiến dịch.'
  return `<section class="wrap auth-page">
    <div class="auth-photo">
      ${picture('sisters', '', 'eager')}
      <div>Chung tay <em>đổi thay</em><br>vì thế giới tốt đẹp hơn</div>
    </div>
    <form id="auth-form" method="post">
      <h1>${title}</h1>
      <p>${prompt}</p>
      ${register ? '<label>Họ và tên<input name="name" autocomplete="name" required maxlength="150" placeholder="Nguyễn Văn An"></label>' : ''}
      <label>Địa chỉ email<input type="email" name="email" autocomplete="username" required maxlength="254" placeholder="ban@example.com"></label>
      <label>Mật khẩu<input type="password" name="password" required maxlength="255"
        ${register ? 'minlength="8" autocomplete="new-password" placeholder="Ít nhất 8 ký tự"' : 'autocomplete="current-password" placeholder="Nhập mật khẩu"'}></label>
      ${register ? '<label>Xác nhận mật khẩu<input name="confirm" type="password" autocomplete="new-password" required maxlength="255" placeholder="Nhập lại mật khẩu"></label>' : ''}
      <div class="auth-options">
        <label><input type="checkbox" id="show-password"> Hiện mật khẩu</label>
        <label><input type="checkbox" name="remember"> Ghi nhớ đăng nhập</label>
      </div>
      <output role="alert"></output>
      <button type="submit" class="button">${title}</button>
      <p class="switch-auth">${register
        ? `Đã có tài khoản? <a href="#login${suffix}">Đăng nhập</a>`
        : `Chưa có tài khoản? <a href="#register${suffix}">Đăng ký</a>`}</p>
    </form>
  </section>`
}

function setupAuth(register, destination) {
  const form = document.querySelector('#auth-form')
  const submit = form.querySelector('button')
  const output = form.querySelector('output')
  form.querySelector('#show-password').onchange = event => {
    for (const field of form.querySelectorAll('[name=password], [name=confirm]')) {
      field.type = event.target.checked ? 'text' : 'password'
    }
  }
  form.onsubmit = async event => {
    event.preventDefault()
    if (register && form.elements.password.value !== form.elements.confirm.value) {
      output.textContent = 'Mật khẩu xác nhận không khớp.'
      return
    }
    output.textContent = ''
    submit.disabled = true
    try {
      const data = await postForm(register ? '/api/register' : '/api/login', form)
      setAccount(data)
      location.replace('#' + (destination || 'home'))
    } catch (error) {
      output.textContent = error.message
    } finally {
      submit.disabled = false
    }
  }
}

function campaignRequestPage() {
  return `<section class="wrap request-page">
    <div class="request-form">
      <h1>Mở chiến dịch</h1>
      <p>Gửi thông tin để ban quản trị xét duyệt trước khi chiến dịch được công khai.</p>
      <form id="campaign-request" method="post">
        <label>Tên chiến dịch<input name="title" required maxlength="200" placeholder="Ví dụ: Áo ấm cho em vùng cao"></label>
        <label>Mục tiêu quyên góp (VNĐ)<input type="number" min="1" max="999999999999999" name="target" placeholder="50.000.000" required></label>
        <label>Mô tả chiến dịch<textarea name="description" rows="5" maxlength="5000" required
          placeholder="Bạn muốn giúp ai và dự kiến sử dụng số tiền quyên góp như thế nào?"></textarea></label>
        <label>Liên kết tài liệu minh chứng (nếu có)<input type="url" name="document" maxlength="500" placeholder="https://"></label>
        <label><input type="checkbox" id="for-organization"> Tôi đại diện cho một tổ chức</label>
        <fieldset class="fields" hidden disabled>
          <label>Tên tổ chức<input name="organization" required maxlength="200"></label>
          <label>Số đăng ký<input name="registration" required maxlength="50"></label>
        </fieldset>
        <output role="status"></output>
        <button class="button" type="submit">Gửi yêu cầu</button>
      </form>
    </div>
    <aside class="request-history">
      ${picture('accredit')}
      <h2>Yêu cầu của tôi</h2>
      <p>${escapeHtml(currentUser.name)}<br>${escapeHtml(currentUser.email)}</p>
      <div id="requests" aria-live="polite"></div>
    </aside>
  </section>`
}

async function loadRequests() {
  const history = document.querySelector('#requests')
  if (!history) return
  const status = {PENDING: 'Chờ duyệt', APPROVED: 'Đã duyệt', REJECTED: 'Đã từ chối'}
  history.textContent = 'Đang tải yêu cầu…'
  try {
    const data = await requestJson('/api/campaign-requests')
    history.innerHTML = data.requests.map(item => `<div>
      <small>#${item.id} · ${status[item.status]}</small>
      <strong>${escapeHtml(item.title)}</strong>
      ${money(item.target)} · ${item.submitted}
    </div>`).join('') || 'Bạn chưa gửi yêu cầu nào.'
  } catch (error) {
    history.textContent = error.message
  }
}

function setupCampaignRequest() {
  const form = document.querySelector('#campaign-request')
  const fields = form.querySelector('fieldset')
  const submit = form.querySelector('button')
  const output = form.querySelector('output')
  form.querySelector('#for-organization').onchange = event => {
    fields.disabled = fields.hidden = !event.target.checked
  }
  loadRequests()
  form.onsubmit = async event => {
    event.preventDefault()
    submit.disabled = true
    output.textContent = 'Đang gửi yêu cầu…'
    try {
      const data = await postForm('/api/campaign-requests', form)
      form.reset()
      fields.disabled = fields.hidden = true
      output.textContent = `Đã gửi yêu cầu #${data.id}. Chiến dịch đang chờ duyệt.`
      await loadRequests()
    } catch (error) {
      output.textContent = error.message
    } finally {
      submit.disabled = false
    }
  }
}

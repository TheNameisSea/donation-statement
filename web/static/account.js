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
      ${canManage() ? '<a href="#me/campaigns">Quản lý chiến dịch</a>' : ''}
      ${canManage() || currentUser.is_org_member ? '<a href="#me/organizations">Tổ chức</a>' : ''}
      <a href="#request">Mở chiến dịch</a>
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
  if (destination === 'request') prompt = 'Đăng nhập để mở chiến dịch hoặc theo dõi đề xuất của bạn.'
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
      <div id="campaign-setup">Đang tải thông tin…</div>
    </div>
    <aside class="request-history">
      ${picture('accredit')}
      <h2>Yêu cầu của tôi</h2>
      <div id="requests" aria-live="polite"></div>
    </aside>
  </section>`
}

async function setupCampaignRequest() {
  const setup = document.querySelector('#campaign-setup')
  const history = document.querySelector('#requests')
  let workspace, profile
  try {
    // Verification may have changed since this session signed in.
    [workspace, profile] = await Promise.all([requestJson('/api/me'), requestJson('/api/campaigns')])
  } catch (error) {
    setup.textContent = error.message
    setup.append(actionButton('Thử lại', setupCampaignRequest))
    return
  }
  if (!setup.isConnected) return
  if (!profile.user || profile.user.id !== currentUser?.id) return start()
  setAccount(profile)
  const personal = {id:currentUser.person_party_id, name:currentUser.name, verified:currentUser.is_authorized}
  const owners = [personal, ...workspace.organizations.filter(org => org.my_role === 'MANAGER').map(org => ({
    id:org.org_party_id, name:org.legal_name, verified:org.is_verified, registration:org.registration_no
  }))]
  const options = owners.map(owner => [owner.id, owner.name + (owner.verified ? '' : ' · Chưa xác minh')])
  options.push(['new','Đề xuất cho tổ chức khác'])
  const preferred = owners.find(owner => owner.verified) || personal
  const banks = workspace.banks.map(bank => [bank.bank_bin, bank.short_name])
  setup.innerHTML = `<form id="campaign-request" method="post">
    ${choose('owner_party_id', 'Chủ quỹ', options, preferred.id)}
    <p id="campaign-guide"></p>
    <fieldset class="fields" id="organization-fields">
      <label>Tên tổ chức<input name="organization" required maxlength="200"></label>
      <label>Số đăng ký<input name="registration" required maxlength="50"></label>
    </fieldset>
    <label>Tên chiến dịch<input name="title" required maxlength="200" placeholder="Ví dụ: Áo ấm cho em vùng cao"></label>
    <label>Mục tiêu quyên góp (VNĐ)<input type="number" min="1" max="999999999999999" name="target_amount" placeholder="50000000"></label>
    <label>Mô tả chiến dịch<textarea name="description" rows="4" maxlength="5000"
      placeholder="Bạn muốn giúp ai và dự kiến sử dụng số tiền quyên góp như thế nào?"></textarea></label>
    <fieldset class="fields" id="draft-fields">
      ${textField('collect_start','Ngày bắt đầu quyên góp','date')}
      ${textField('collect_end','Ngày kết thúc quyên góp','date')}
      ${textField('disburse_deadline','Hạn giải ngân','date')}
      ${choose('bank_bin','Ngân hàng',[['','Chọn ngân hàng'], ...banks])}
      <label>Số tài khoản<input name="account_number" required pattern="[0-9A-Za-z]{6,20}" maxlength="20"
        title="Nhập từ 6 đến 20 chữ cái hoặc chữ số"></label>
      <label>Chủ tài khoản<input name="holder_name" required maxlength="150"></label>
    </fieldset>
    <label id="proposal-document">Liên kết tài liệu minh chứng (nếu có)<input type="url" name="document" maxlength="500" placeholder="https://"></label>
    <output role="status"></output>
    <button class="button" type="submit"></button>
  </form>`
  const form = setup.querySelector('form')
  const fields = form.elements
  const target = fields.target_amount
  const draft = form.querySelector('#draft-fields')
  const organization = form.querySelector('#organization-fields')
  const guide = form.querySelector('#campaign-guide')
  const output = form.querySelector('output')
  const submit = form.querySelector('button')
  fields.bank_bin.required = true

  function updateOwner() {
    const owner = owners.find(item => String(item.id) === fields.owner_party_id.value)
    const create = Boolean(owner?.verified)
    draft.disabled = draft.hidden = !create
    organization.disabled = organization.hidden = create || owner === personal
    fields.organization.readOnly = fields.registration.readOnly = Boolean(owner)
    fields.organization.value = owner?.registration ? owner.name : ''
    fields.registration.value = owner?.registration || ''
    fields.document.disabled = form.querySelector('#proposal-document').hidden = create
    target.name = create ? 'target_amount' : 'target'
    target.required = fields.description.required = !create
    submit.textContent = create ? 'Tạo chiến dịch' : 'Gửi yêu cầu'
    output.textContent = ''
    if (create) {
      guide.textContent = 'Dùng tài khoản ngân hàng riêng cho chiến dịch. Bạn có thể kích hoạt bản nháp sau khi quản trị viên xác minh tài khoản.'
    } else {
      const next = owner === personal || !canManage()
        ? linkTo('me/kyc','Xác minh danh tính') : linkTo('me/organizations','Quản lý tổ chức')
      guide.innerHTML = `Bạn có thể gửi đề xuất trước khi chủ quỹ được xác minh. ${next}`
    }
  }
  fields.owner_party_id.onchange = updateOwner
  updateOwner()

  async function loadRequests() {
    try {
      const {requests} = await requestJson('/api/campaign-requests')
      history.textContent = requests.length ? '' : 'Bạn chưa gửi yêu cầu nào.'
      for (const item of requests) {
        const entry = document.createElement('div')
        entry.innerHTML = `<small>#${item.id} · ${statusNames[item.status]}</small>
          <strong>${escapeHtml(item.title)}</strong>${money(item.target)} · ${item.submitted}
          ${item.reviewed ? '<br><small>Xét duyệt: ' + escapeHtml(item.reviewed) + '</small>' : ''}
          ${item.organization_name ? '<br>' + escapeHtml(item.organization_name) : ''}
          ${item.status === 'REJECTED' ? reviewReason(item.review_note) : ''}`
        if (item.status === 'APPROVED') {
          const owner = item.registration_no
            ? owners.find(candidate => candidate.registration === item.registration_no) : personal
          if (owner?.verified) {
            entry.append(actionButton('Dùng đề xuất', () => {
              fields.owner_party_id.value = owner.id
              updateOwner()
              fields.title.value = item.title
              target.value = item.target
              fields.description.value = item.description || ''
              fields.title.focus()
            }))
          } else {
            entry.insertAdjacentHTML('beforeend', '<br>' + (item.registration_no && canManage()
              ? linkTo('me/organizations','Kiểm tra xác minh tổ chức') : linkTo('me/kyc','Xác minh danh tính để tiếp tục')))
          }
        }
        history.append(entry)
      }
    } catch (error) { history.textContent = error.message }
  }

  form.onsubmit = async event => {
    event.preventDefault()
    if (submit.disabled) return
    const create = !draft.disabled
    if (create && (fields.collect_start.value > fields.collect_end.value ||
                   fields.collect_end.value > fields.disburse_deadline.value)) {
      output.textContent = 'Ngày kết thúc phải từ ngày bắt đầu đến hạn giải ngân.'
      return
    }
    submit.disabled = true
    output.textContent = create ? 'Đang tạo chiến dịch…' : 'Đang gửi yêu cầu…'
    try {
      if (create) {
        const result = await postForm('/api/me/create_campaign', form)
        if (form.isConnected) location.hash = 'manage/' + result.campaign_id
      } else {
        const result = await postForm('/api/campaign-requests', form)
        form.reset()
        updateOwner()
        output.textContent = `Đã gửi yêu cầu #${result.id}. Đề xuất đang chờ duyệt.`
        await loadRequests()
      }
    } catch (error) {
      output.textContent = error.message
    } finally {
      submit.disabled = false
    }
  }
  loadRequests()
}

const money = amount => BigInt(amount).toLocaleString('vi-VN') + ' ₫'
const canManage = () => currentUser?.is_authorized || currentUser?.is_manager
const displayDate = value => value ? value.slice(0, 10).split('-').reverse().join('/') + (value.length > 10 ? ' ' + value.slice(11, 16) : '') : '—'
const linkTo = (route, label) => `<a class="text-link" href="#${escapeHtml(route)}">${escapeHtml(label)}</a>`
const safeLink = url => /^https?:\/\//i.test(url) ? `<a class="text-link" href="${escapeHtml(url)}" rel="noopener noreferrer" target="_blank">Mở tài liệu ↗</a>` : '—'
const textField = (name, label, type='text', value='', required=true) =>
  `<label>${label}<input type="${type}" name="${name}" value="${escapeHtml(value)}" ${required ? 'required' : ''} ${type === 'number' ? 'min="1" step="1"' : ''}></label>`
const hidden = (name, value) => `<input type="hidden" name="${name}" value="${escapeHtml(value)}">`
const statusNames = {
  ACTIVE: 'Đang hoạt động', CLOSED: 'Đã kết thúc', CANCELLED: 'Đã hủy', DRAFT: 'Bản nháp',
  LOCKED: 'Đã khóa', DEACTIVATED: 'Đã vô hiệu hóa',
  PENDING: 'Chờ duyệt', APPROVED: 'Đã duyệt', REJECTED: 'Đã từ chối', REVOKED: 'Đã thu hồi',
  PLANNED: 'Đã lên kế hoạch', IN_PROGRESS: 'Đang thực hiện', COMPLETED: 'Đã hoàn thành',
  HIGH: 'Cao', MEDIUM: 'Trung bình', LOW: 'Thấp'
}
const paymentNames = {PENDING: 'Chờ thanh toán', MATCHED: 'Đã xác nhận', EXPIRED: 'Đã hết hạn'}
const transactionNames = {
  DONATION: 'Ủng hộ', ANONYMOUS_IN: 'Tiền nhận ẩn danh', TRANSFER_IN: 'Chuyển đến',
  OUTFLOW: 'Khoản chi', TRANSFER_OUT: 'Chuyển đi'
}
const transactionOptions = [['','Tất cả'], ...Object.entries(transactionNames)]
const flagNames = {
  HIGH_RETENTION: 'Chiến dịch giữ tiền quá hạn',
  OWNER_HIGH_RETENTION: 'Chủ chiến dịch giữ tiền quá hạn',
  REPEATED_EXTENSION: 'Gia hạn nhiều lần',
  UNEXPLAINED_OUTFLOW: 'Khoản chi chưa giải trình đầy đủ',
  TRANSFER_MISMATCH: 'Chuyển quỹ chưa khớp',
  BUDGET_PATCHED: 'Tăng ngân sách sau khi chi vượt mức',
  HIGH_OVERHEAD: 'Chi phí vận hành cao',
  MONEY_AFTER_CLOSE: 'Nhận tiền sau khi đóng hoặc hủy'
}

function optionLabel(name, value) {
  if (name === 'member_role' || name === 'my_role') return value === 'MANAGER' ? 'Quản lý' : 'Thành viên'
  if (name === 'flag_type') return flagNames[value] ?? 'Cảnh báo khác'
  if (name === 'derived_status') return paymentNames[value] ?? value
  if (name === 'status' || name === 'severity') return statusNames[value] ?? value
  return value
}

const choose = (name, label, options, value='') => `<label>${label}<select name="${name}">${options.map(option => {
  const [key, title] = Array.isArray(option) ? option : [option, optionLabel(name, option)]
  return `<option value="${escapeHtml(key)}" ${String(key) === String(value) ? 'selected' : ''}>${escapeHtml(title)}</option>`
}).join('')}</select></label>`
function statusLabel(value, row) {
  const label = optionLabel(row?.derived_status ? 'derived_status' : 'status', value)
  return `<span class="status" data-state="${escapeHtml(value)}">${escapeHtml(label)}</span>`
}
const submit = label => `<button class="button">${label}</button>`

const flagExplanations = {
  HIGH_RETENTION: 'Chiến dịch vẫn giữ một phần lớn số tiền đã nhận dù đã quá hạn giải ngân.',
  OWNER_HIGH_RETENTION: 'Chủ chiến dịch vẫn giữ một phần lớn số tiền quyên góp dù đã quá hạn giải ngân.',
  REPEATED_EXTENSION: 'Chiến dịch đã lùi hạn giải ngân nhiều hơn số lần cho phép.',
  UNEXPLAINED_OUTFLOW: 'Có khoản chi đã quá hạn giải trình mà vẫn thiếu chứng từ hoặc chưa được phân bổ hết.',
  TRANSFER_MISMATCH: 'Đã quá hạn đối soát nhưng khoản tiền chuyển đi vẫn chưa có giao dịch nhận tương ứng.',
  BUDGET_PATCHED: 'Ngân sách dự án được tăng sau khi số tiền đã chi vượt ngân sách cũ.',
  HIGH_OVERHEAD: 'Chi phí vận hành chiếm tỷ trọng quá cao trong tổng chi tiêu của chiến dịch.',
  MONEY_AFTER_CLOSE: 'Chiến dịch nhận thêm tiền sau khi kết thúc hoặc bị hủy.'
}

function flagLabel(type) {
  const text = flagExplanations[type] ?? 'Cảnh báo này cần được kiểm tra.'
  return `<small class="flag-label">*${escapeHtml(text)}</small>`
}

async function openDesk(route, index) {
  const [title, load, role] = deskRoutes[route]
  main.innerHTML = '<section class="desk wrap"><h1></h1><div id="workspace"></div></section>'
  const panel = main.querySelector('#workspace')
  window.scrollTo(0, 0)
  if (role && (!currentUser || (role !== 'LOGIN' && currentUser.role !== role))) {
    main.querySelector('h1').textContent = 'Không có quyền truy cập'
    document.title = 'Không có quyền truy cập'
    panel.innerHTML = currentUser ? button('home', 'Trang chủ') : button('login', 'Đăng nhập')
    return
  }
  document.title = title + ' | Sao kê thiện nguyện'
  main.querySelector('h1').textContent = title
  panel.textContent = 'Đang tải…'
  try {
    await load(panel, index, route)
  } catch (error) {
    panel.textContent = error.message
  }
}

function tabs(panel, route, labels, selected) {
  const active = Object.hasOwn(labels, selected) ? selected : Object.keys(labels)[0]
  panel.innerHTML = `<div class="tabs">${Object.entries(labels).map(([key, label]) =>
    `<a href="#${route}/${key}" ${key === active ? 'aria-current="page"' : ''}>${label}</a>`).join('')}</div>`
  return active
}

function actionButton(label, handler) {
  const control = document.createElement('button')
  control.type = 'button'
  control.className = 'tool'
  control.textContent = label
  control.onclick = async () => {
    control.disabled = true
    try { await handler() }
    catch (error) { alert(error.message) }
    finally { control.disabled = false }
  }
  return control
}

// Column renderers return trusted markup. Plain database values always use textContent.
function gridTable(panel, rows, columns, actions, filters=[], searchable=true, extraSearchKeys=[]) {
  const block = document.createElement('div')
  block.className = 'data-block'
  panel.append(block)
  if (!rows.length) {
    block.textContent = 'Chưa có dữ liệu.'
    return
  }
  const keys = Object.keys(columns)
  const searchKeys = keys.concat(extraSearchKeys)
  const filterHtml = filters.map(key => choose(key, columns[key][0],
    [['', 'Tất cả'], ...new Set(rows.map(row => row[key]).filter(value => value != null))])).join('')
  block.innerHTML = `<div class="tools" ${searchable ? '' : 'hidden'}>${textField('search','Tìm kiếm','search','',false)}${filterHtml}</div>
    <div class="scroll"><table><thead><tr></tr></thead><tbody></tbody></table></div><div class="pager"></div>`
  const header = block.querySelector('tr')
  let page = 0, sortKey, order = 1
  for (const key of keys) {
    const th = document.createElement('th')
    th.append(actionButton(columns[key][0] + ' ↕', () => {
      order = sortKey === key ? -order : 1
      sortKey = key
      page = 0
      paint()
    }))
    header.append(th)
  }
  if (actions) header.insertAdjacentHTML('beforeend', '<th>Thao tác</th>')
  const search = block.querySelector('input')
  const selects = [...block.querySelectorAll('select')]
  const body = block.querySelector('tbody')
  const pager = block.querySelector('.pager')
  function paint() {
    const term = search.value.trim().toLowerCase()
    const matches = rows.filter(row => selects.every(s => !s.value || String(row[s.name]) === s.value) &&
      searchKeys.some(key => {
        const value = row[key] ?? ''
        return String(value).toLowerCase().includes(term) ||
          String(optionLabel(key, value)).toLowerCase().includes(term)
      }))
    if (sortKey) matches.sort((a,b) => order * String(a[sortKey]).localeCompare(String(b[sortKey]), 'vi', {numeric:true}))
    body.replaceChildren()
    for (const row of matches.slice(page * 20, page * 20 + 20)) {
      const line = body.insertRow()
      for (const key of keys) {
        const cell = line.insertCell()
        const format = columns[key][1]
        if (format) cell.innerHTML = format(row[key], row)
        else cell.textContent = row[key] ?? '—'
      }
      if (actions) line.insertCell().append(...actions(row))
    }
    pager.replaceChildren(`${matches.length} kết quả`)
    if (page) pager.append(actionButton('← Trước', () => { page--; paint() }))
    if ((page + 1) * 20 < matches.length) pager.append(actionButton('Sau →', () => { page++; paint() }))
  }
  block.oninput = () => { page = 0; paint() }
  paint()
}

function edit(label, action, fields, intro='', setup, refresh=start) {
  return actionButton(label, async () => {
    const content = typeof fields === 'function' ? await fields() : fields
    const dialog = document.createElement('dialog')
    dialog.className = 'desk'
    dialog.innerHTML = `<form><div class="row"><h2>${label}</h2><button type="button" aria-label="Đóng">✕</button></div>
      ${intro}${content}<output role="alert"></output><div class="dialog-actions">${submit('Xác nhận')}</div></form>`
    document.body.append(dialog)
    const form = dialog.querySelector('form')
    form.querySelector('button').onclick = () => dialog.close()
    dialog.onclose = () => dialog.remove()
    if (setup) setup(form)
    form.onsubmit = async event => {
      event.preventDefault()
      const save = form.querySelector('.button')
      if (save.disabled) return
      const buttons = form.querySelectorAll('.dialog-actions button')
      buttons.forEach(button => { button.disabled = true })
      try {
        const endpoint = typeof action === 'function' ? action(form) : action
        await postForm('/api/' + endpoint, form)
        dialog.close()
        if (action === 'me/delete_campaign') history.replaceState(null,'','#me/campaigns')
        await refresh()
        const note = document.createElement('div')
        note.className = 'notice'
        note.role = 'status'
        note.textContent = 'Đã lưu thay đổi.'
        main.prepend(note)
        setTimeout(() => note.remove(), 3500)
      } catch (error) {
        form.querySelector('output').textContent = error.message
        buttons.forEach(button => { button.disabled = false })
      }
    }
    dialog.showModal()
  })
}

const reviewOptions = [['APPROVED','Phê duyệt'],['REJECTED','Từ chối']]
const verification = value => statusLabel(value ? 'Đã xác minh' : 'Chờ xác minh')
const organizationColumns = {
  legal_name:['Tổ chức'], registration_no:['Đăng ký'], is_verified:['Xác minh',verification],
  address:['Địa chỉ'], contact_email:['Email'], member_count:['Thành viên']
}

async function adminPage(panel, index) {
  const data = await requestJson('/api/admin')
  const page = tabs(panel, 'admin', {
    accounts:'Tài khoản ngân hàng', transactions:'Giao dịch', kyc:'Xác minh danh tính', proposals:'Đề xuất',
    organizations:'Tổ chức', users:'Người dùng', config:'Cấu hình', bank:'Giả lập ngân hàng'
  }, index)
  if (page === 'transactions') return adminTransactions(panel, data.accounts)
  if (page === 'accounts') {
    gridTable(panel, data.accounts, {
      title:['Chiến dịch'], owner_name:['Đơn vị'], bank_bin:['BIN'], account_number:['Số tài khoản'],
      holder_name:['Chủ tài khoản'], status:['Trạng thái',statusLabel], is_account_verified:['Xác minh',verification]
    }, row => row.is_account_verified ? [] : [edit('Xác minh','admin/verify_bank_account',
      hidden('account_id', row.account_id), `<p>${escapeHtml(row.holder_name)} · ${escapeHtml(row.account_number)}</p>`)],
    ['status','is_account_verified'])
  }
  if (page === 'users') {
    gridTable(panel, data.users, {
      user_id:['ID'], display_name:['Họ tên'], email:['Email'], role:['Vai trò'], status:['Trạng thái',statusLabel]
    }, row => row.user_id === currentUser.id ? ['Bạn'] : [edit('Chỉnh sửa','admin/update_user',
      hidden('target_user_id',row.user_id) + choose('role','Vai trò',['USER','ADMIN','AUDITOR'],row.role) +
      choose('status','Trạng thái',['ACTIVE','LOCKED','DEACTIVATED'],row.status), escapeHtml(row.email))],
    ['role','status'])
  }
  if (page === 'organizations') {
    gridTable(panel,data.organizations,organizationColumns,row => row.is_verified ? [] :
      [edit('Xác minh','admin/verify_organization',hidden('org_party_id',row.org_party_id),escapeHtml(row.legal_name))],
    ['is_verified','member_count'])
  }
  if (page === 'proposals') {
    panel.insertAdjacentHTML('beforeend','<p>Đề xuất được duyệt vẫn cần tạo chiến dịch và xác minh tài khoản ngân hàng trước khi mở quỹ.</p>')
    gridTable(panel,data.proposals,{
      title:['Đề xuất'],display_name:['Người gửi'],target_amount:['Mục tiêu',money],organization_name:['Tổ chức'],
      submitted_at:['Ngày gửi',displayDate],status:['Trạng thái',statusLabel]
    }, row => row.status !== 'PENDING' || row.user_id === currentUser.id ? [] :
      [edit('Xét duyệt','admin/review_campaign_request',
        hidden('request_id',row.request_id) + choose('decision','Quyết định',reviewOptions),
        `<p>${escapeHtml(row.description)}</p>${escapeHtml(row.registration_no)} ${safeLink(row.document_url)}`)],
    ['status','display_name'])
  }
  if (page === 'kyc') {
    gridTable(panel,data.kyc,{
      request_id:['Mã'],display_name:['Họ tên'],submitted_at:['Ngày gửi',displayDate],
      reviewed_at:['Ngày xử lý',displayDate],status:['Trạng thái',statusLabel]
    }, row => {
      const pending = row.status === 'PENDING'
      const controls = []
      if (pending || row.status === 'APPROVED') {
        controls.push(edit(pending ? 'Xét duyệt' : 'Thu hồi',pending ? 'admin/review_kyc' : 'admin/revoke_kyc',
          hidden('request_id',row.request_id) + (pending ? choose('decision','Quyết định',reviewOptions) : '') +
          textField('review_note','Lý do (bắt buộc khi từ chối hoặc thu hồi)','text','',!pending),escapeHtml(row.display_name)))
      }
      controls.unshift(actionButton('Hồ sơ', async () => {
        const detail = await requestJson('/api/admin/kyc/'+row.request_id)
        if (!panel.isConnected) return
        const dialog = document.createElement('dialog')
        dialog.className = 'desk'
        dialog.innerHTML = `<h2>${escapeHtml(detail.full_name)}</h2><p>Ngày sinh · ${displayDate(detail.date_of_birth)}</p>
          <p>CCCD · ${escapeHtml(detail.national_id || '—')}</p><p>Điện thoại · ${escapeHtml(detail.phone || '—')}</p>
          ${safeLink(detail.document_url)}<p>${escapeHtml(detail.review_note)}</p><form method="dialog">${submit('Đóng')}</form>`
        document.body.append(dialog)
        dialog.onclose = () => dialog.remove()
        dialog.showModal()
      }))
      return controls
    },['status','display_name'])
  }
  if (page === 'config') {
    gridTable(panel,data.config,{config_key:['Thiết lập'],description:['Mô tả'],config_value:['Giá trị'],value_type:['Kiểu']},
      row => [edit('Điều chỉnh','admin/update_config',hidden('config_key',row.config_key) +
        textField('config_value','Giá trị mới','text',row.config_value),escapeHtml(row.config_key))],['value_type','config_key'])
  }
  if (page === 'bank') bankSimulator(panel, data)
}

function adminTransactions(panel, accounts) {
  const campaigns = accounts.map(row => [row.campaign_id, '#' + row.campaign_id + ' · ' + row.title])
  panel.insertAdjacentHTML('beforeend', `<form class="tools ledger-filters">
    <label>Tìm giao dịch<input type="search" name="q" maxlength="500"
      placeholder="Mã giao dịch, mã ngân hàng, người ủng hộ, nội dung…"></label>
    ${choose('campaign','Chiến dịch',[['','Tất cả chiến dịch'], ...campaigns])}
    ${choose('direction','Dòng tiền',[['','Tất cả'],['IN','Tiền vào'],['OUT','Tiền ra']])}
    ${choose('kind','Loại giao dịch',transactionOptions)}
    ${textField('start','Từ ngày','date','',false)}${textField('end','Đến ngày','date','',false)}
    <div>${submit('Tìm kiếm')} <button class="tool" type="reset">Đặt lại</button></div>
  </form><div class="data-block ledger" aria-live="polite"></div>`)
  const form = panel.querySelector('form')
  const results = panel.querySelector('.ledger')
  let latest = 0
  async function show(page = 1, filters = new URLSearchParams(new FormData(form))) {
    const request = ++latest
    results.textContent = 'Đang tải giao dịch…'
    filters.set('page', page)
    try {
      const data = await requestJson('/api/admin/transactions?' + filters)
      if (latest !== request || !panel.isConnected) return
      if (!data.entries.length) {
        results.textContent = 'Không tìm thấy giao dịch phù hợp.'
        return
      }
      results.innerHTML = `<div class="row"><strong>${data.total} giao dịch</strong><div class="pager"></div></div>
        <div class="scroll"><table><thead><tr><th>Giao dịch</th><th>Thời gian</th><th>Chiến dịch</th>
        <th>Loại giao dịch</th><th>Số tiền</th><th>Thao tác</th></tr></thead><tbody></tbody></table></div>`
      const pager = results.querySelector('.pager')
      if (page > 1) pager.append(actionButton('← Trước', () => show(page - 1, filters)))
      pager.append('Trang ' + page)
      if (data.more) pager.append(actionButton('Sau →', () => show(page + 1, filters)))
      const body = results.querySelector('tbody')
      for (const row of data.entries) {
        const line = body.insertRow()
        line.innerHTML = `<td><b>#${row.txn_id}</b><small>${escapeHtml(row.bank_txn_id)}</small></td>
          <td>${displayDate(row.occurred_at)}</td><td>${escapeHtml(row.title)}</td>
          <td>${transactionNames[row.txn_type]}<small>${escapeHtml(donorName(row))}</small></td>
          <td>${transactionAmount(row)}</td>`
        line.insertCell().append(actionButton('Chi tiết', () => inspectTransaction(row, accounts)))
      }
    } catch (error) {
      if (request === latest) results.textContent = error.message
    }
  }
  form.onsubmit = event => { event.preventDefault(); show() }
  form.onreset = () => show(1, new URLSearchParams())
  return show()
}

function donorName(row) {
  return row.donor_display === 'Anonymous' ? 'Ẩn danh' : row.donor_display
}

function transactionAmount(row) {
  const incoming = row.direction === 'IN'
  return `<b class="${incoming ? 'incoming' : 'outgoing'}">${incoming ? '+' : '−'}${money(row.amount)}</b>`
}

function inspectTransaction(row, accounts) {
  const fields = [
    ['Chiến dịch', '#' + row.campaign_id + ' · ' + row.title],
    ['Chủ tài khoản', row.holder_name],
    ['Tài khoản quỹ', row.account_number + ' · BIN ' + row.bank_bin],
    ['Mã giao dịch ngân hàng', row.bank_txn_id],
    ['Nội dung', row.content || '—']
  ]
  if (row.donor_display) fields.push(['Người ủng hộ', donorName(row)])
  if (row.ref_code) fields.push(['Mã ủng hộ', row.ref_code])
  if (row.counterparty_campaign_id) {
    const other = accounts.find(item => item.campaign_id === row.counterparty_campaign_id)
    fields.push([row.direction === 'IN' ? 'Quỹ gửi' : 'Quỹ nhận', other?.title || '#' + row.counterparty_campaign_id],
      ['Giao dịch đối ứng', row.paired_txn_id ? '#' + row.paired_txn_id : 'Chưa khớp'])
  }
  if (row.txn_type === 'OUTFLOW') {
    fields.push(['Đã phân bổ', money(row.allocated_amount)], ['Số chứng từ', row.evidence_count],
      ['Giải trình', row.is_fully_explained ? 'Đầy đủ' : 'Chưa đầy đủ'])
  }
  const dialog = document.createElement('dialog')
  dialog.className = 'desk ledger-detail'
  dialog.setAttribute('aria-labelledby','transaction-title')
  dialog.innerHTML = `<h2 id="transaction-title">Giao dịch #${row.txn_id}</h2>
    <p>${transactionNames[row.txn_type]} · ${displayDate(row.occurred_at)} · ${transactionAmount(row)}</p>
    <dl>${fields.map(([label, value]) => `<dt>${label}</dt><dd>${escapeHtml(value)}</dd>`).join('')}</dl>
    ${row.paired_txn_id ? linkTo('cause/' + row.counterparty_campaign_id + '/' + row.paired_txn_id,'Xem giao dịch đối ứng') : ''}
    <form class="row" method="dialog">
      ${row.txn_type === 'OUTFLOW' ? linkTo('outflow/' + row.txn_id,'Xem giải trình') :
        linkTo('cause/' + row.campaign_id + '/' + row.txn_id,'Xem trên sao kê')}
      ${submit('Đóng')}
    </form>`
  document.body.append(dialog)
  dialog.onclose = () => dialog.remove()
  dialog.showModal()
}

function bankSimulator(panel, data) {
  const accounts = data.accounts.filter(row => row.is_account_verified)
  const options = accounts.map(row => [row.campaign_id, row.title + ' · ' + row.account_number])
  panel.insertAdjacentHTML('beforeend', `<form class="sim">
    <h2>Ngân hàng thử nghiệm</h2>
    ${choose('intent','Yêu cầu đang chờ',[['','Giao dịch khác'], ...data.pending.map(item =>
      [item.intent_id, item.ref_code + ' · ' + money(item.expected_amount)])])}
    ${choose('campaign','Chiến dịch',options)}
    <div class="tools">${choose('direction','Giao dịch',[['IN','Nhận tiền'],['OUT','Chi / hoàn tiền'],['TRANSFER','Chuyển giữa hai quỹ']])}
    ${textField('amount','Số tiền (VNĐ)','number',500000)}</div>
    ${textField('content','Nội dung','text','',false)}
    <div id="recipient">${choose('destination','Quỹ nhận',options)}</div>
    <div id="vendor" class="tools">${textField('counterparty_bank_bin','BIN đối tác','text','',false)}
    ${textField('counterparty_account','Tài khoản đối tác','text','',false)}
    ${textField('counterparty_name','Tên đối tác','text','',false)}</div>
    ${submit('Gửi giao dịch')} <button class="tool" type="button" disabled>Gửi lại lần cuối</button>
    <output role="status"></output></form>`)
  const form = panel.querySelector('form')
  const fields = form.elements
  const output = form.querySelector('output')
  const resend = form.querySelector('.tool')
  const send = form.querySelector('.button')
  let last = []
  fields.direction.onchange = () => {
    form.querySelector('#recipient').hidden = fields.direction.value !== 'TRANSFER'
    form.querySelector('#vendor').hidden = fields.direction.value !== 'OUT'
  }
  fields.direction.onchange()
  fields.intent.onchange = () => {
    const intent = data.pending.find(item => item.intent_id === Number(fields.intent.value))
    if (!intent) return
    fields.direction.value = 'IN'
    fields.direction.onchange()
    fields.campaign.value = intent.campaign_id
    fields.amount.value = intent.expected_amount
    fields.content.value = intent.ref_code
  }
  function makeEvent(account, direction, other) {
    const event = new FormData()
    event.set('bank_txn_id','FT' + crypto.randomUUID().replaceAll('-',''))
    event.set('occurred_at',new Date().toISOString())
    event.set('bank_bin',account.bank_bin)
    event.set('account_number',account.account_number)
    event.set('direction',direction)
    event.set('amount',fields.amount.value)
    event.set('content',fields.content.value)
    if (other) {
      event.set('counterparty_bank_bin',other.bank_bin)
      event.set('counterparty_account',other.account_number)
    } else if (direction === 'OUT') {
      for (const name of ['counterparty_bank_bin','counterparty_account','counterparty_name']) event.set(name,fields[name].value)
    }
    return event
  }
  async function deliver() {
    send.disabled = resend.disabled = true
    output.textContent = 'Đang gửi…'
    const results = []
    try {
      for (const body of last) {
        const response = await requestJson('/api/admin/simulator',{method:'POST',body,headers:{'X-CSRFToken':csrfToken}})
        results.push(response.result + ' #' + response.txn_id)
      }
      output.textContent = results.join(' · ')
      if (fields.intent.value) {
        const status = await requestJson('/api/intents/' + fields.intent.value)
        if (status.derived_status !== 'PENDING') fields.intent.selectedOptions[0].remove()
      }
      await refreshCampaigns()
    } catch (error) {
      output.textContent = results.join(' · ') + ' ' + error.message
    } finally {
      send.disabled = resend.disabled = false
    }
  }
  resend.onclick = deliver
  form.onsubmit = event => {
    event.preventDefault()
    const account = accounts.find(row => row.campaign_id === Number(fields.campaign.value))
    const other = accounts.find(row => row.campaign_id === Number(fields.destination.value))
    if (fields.direction.value === 'TRANSFER') {
      if (account === other) {
        output.textContent = 'Hãy chọn hai quỹ khác nhau.'
        return
      }
      last = [makeEvent(account,'OUT',other),makeEvent(other,'IN',account)]
    } else last = [makeEvent(account,fields.direction.value)]
    deliver()
  }
}

async function auditPage(panel, index) {
  const page = tabs(panel,'auditor',{flags:'Cảnh báo',log:'Nhật ký',correct:'Điều chỉnh liên kết'},index)
  if (page === 'correct') {
    panel.append(edit('Điều chỉnh giao dịch','auditor/correct_transaction',
      textField('txn_id','Mã giao dịch','number') + choose('action','Thao tác',[
        ['LINK_INTENT','Ghép yêu cầu'],['UNLINK_INTENT','Bỏ ghép yêu cầu'],['SET_PAIR','Ghép chuyển quỹ'],['CLEAR_PAIR','Bỏ ghép chuyển quỹ']]) +
      textField('intent_id','Mã yêu cầu thanh toán','number','',false) +
      textField('paired_txn_id','Mã giao dịch đối ứng','number','',false) + textField('reason','Lý do')))
    return
  }
  if (page === 'flags') {
    const {flags} = await requestJson('/api/auditor')
    panel.append(actionButton('Kiểm tra ngay',async () => {
      await postForm('/api/auditor/detect')
      render()
    }))
    gridTable(panel,flags,{campaign_title:['Chiến dịch'],party_name:['Chủ quỹ'],flag_type:['Loại',flagLabel],
      severity:['Mức độ',statusLabel],details:['Chi tiết']}, row => [
      edit('Xử lý','auditor/resolve_flag',hidden('flag_id',row.flag_id) +
      choose('status','Kết luận',[['RESOLVED','Đã khắc phục'],['DISMISSED','Bỏ qua']]) + textField('note','Ghi chú'),escapeHtml(row.details))
    ],['flag_type','severity'])
    return
  }
  panel.insertAdjacentHTML('beforeend',`<form class="tools">${textField('table','Tên bảng','text','',false)}
    ${textField('actor','Mã người dùng','number','',false)}${submit('Lọc')}</form><div id="logs"></div>`)
  const form = panel.querySelector('form')
  const logs = panel.querySelector('#logs')
  async function show(number) {
    const params = new URLSearchParams(new FormData(form))
    params.set('page',number)
    const data = await requestJson('/api/auditor?' + params)
    logs.replaceChildren()
    gridTable(logs,data.logs,{changed_at:['Thời gian',displayDate],table_name:['Bảng'],row_pk:['Khóa'],
      action:['Thao tác'],actor_name:['Người dùng'],old_data:['Trước'],new_data:['Sau']},null,[],false)
    if (number > 1) logs.append(actionButton('← Trước', () => show(number-1)))
    if (data.more) logs.append(actionButton('Sau →', () => show(number+1)))
  }
  form.onsubmit = event => { event.preventDefault(); show(1).catch(error => { logs.textContent = error.message }) }
  await show(1)
}

const descriptionField = value => `<label>Mô tả<textarea name="description">${escapeHtml(value)}</textarea></label>`
const campaignFields = row => textField('title','Tên chiến dịch','text',row.title) + descriptionField(row.description) +
  textField('target_amount','Mục tiêu (VNĐ)','number',row.target_amount,false)
const projectColumns = {
  name:['Dự án'], status:['Trạng thái',statusLabel], original_budget:['Ban đầu',money],
  current_budget:['Hiện tại',money], spent:['Đã chi',money], remaining_budget:['Còn lại',money]
}

async function personalPage(panel, index) {
  const data = await requestJson('/api/me')
  const labels = {donations:'Khoản ủng hộ', kyc:'Xác minh danh tính'}
  if (canManage()) Object.assign(labels,{campaigns:'Chiến dịch',organizations:'Tổ chức'})
  const page = tabs(panel,'me',labels,index)
  if (page === 'donations') {
    gridTable(panel,data.donations,{ref_code:['Mã'],campaign_title:['Chiến dịch'],expected_amount:['Yêu cầu',money],
      confirmed_amount:['Đã nhận',value => value ? money(value) : '—'],derived_status:['Trạng thái',statusLabel],
      created_at:['Ngày tạo',displayDate],intent_id:['Chi tiết',id => linkTo('payment/'+id,'Xem')]},
      null,['derived_status','campaign_title'])
  }
  if (page === 'kyc') {
    panel.insertAdjacentHTML('beforeend',`<p>Mã cá nhân của bạn · ${currentUser.person_party_id}</p>`)
    if (!data.kyc.some(row => row.status === 'PENDING') && !currentUser.is_authorized) {
      panel.append(edit('Gửi hồ sơ','me/submit_kyc',textField('date_of_birth','Ngày sinh','date') +
        textField('national_id','Số CCCD') + textField('phone','Điện thoại','tel') +
        textField('document_url','Liên kết giấy tờ','url')))
    }
    gridTable(panel,data.kyc,{request_id:['Mã'],submitted_at:['Ngày gửi',displayDate],status:['Trạng thái',statusLabel],
      reviewed_at:['Ngày duyệt',displayDate],review_note:['Phản hồi']},null,['status','request_id'])
  }
  if (page === 'organizations') {
    const contact = org => textField('address','Địa chỉ','text',org.address,false) +
      textField('contact_email','Email','email',org.contact_email,false)
    if (currentUser.is_authorized) panel.append(edit('Tạo tổ chức','me/create_organization',
      textField('legal_name','Tên pháp lý') + textField('registration_no','Số đăng ký') + contact({})))
    gridTable(panel,data.organizations,organizationColumns,row => {
      const org = hidden('org_party_id',row.org_party_id)
      return [edit('Liên hệ','me/update_organization',org + contact(row),escapeHtml(row.legal_name)),
        edit('Thêm / đổi vai trò','me/add_org_member',org + textField('person_party_id','Mã cá nhân','number') +
          choose('member_role','Vai trò',['MEMBER','MANAGER']),escapeHtml(row.legal_name))]
    },['is_verified','member_count'])
    panel.insertAdjacentHTML('beforeend','<h3>Thành viên</h3>')
    for (const member of data.members) member.org = data.organizations.find(org => org.org_party_id === member.org_party_id)?.legal_name
    gridTable(panel,data.members,{org:['Tổ chức'],person_party_id:['Mã cá nhân'],display_name:['Thành viên'],member_role:['Vai trò']},
      row => [edit('Gỡ thành viên','me/remove_org_member',hidden('org_party_id',row.org_party_id) +
        hidden('person_party_id',row.person_party_id),escapeHtml(row.display_name))],['org','member_role'])
    panel.insertAdjacentHTML('beforeend','<h3>Danh bạ tổ chức</h3>')
    gridTable(panel,data.directory,organizationColumns,null,['is_verified','member_count'])
  }
  if (page === 'campaigns') {
    const owners = data.organizations.filter(org => org.is_verified).map(org => [org.org_party_id,org.legal_name])
    if (currentUser.is_authorized) owners.unshift([currentUser.person_party_id,currentUser.name])
    if (owners.length) panel.append(edit('Tạo chiến dịch','me/create_campaign',
      choose('owner_party_id','Chủ quỹ',owners) + campaignFields({}) +
      textField('collect_start','Ngày mở','date') + textField('collect_end','Ngày kết thúc','date') +
      textField('disburse_deadline','Hạn giải ngân','date') +
      choose('bank_bin','Ngân hàng',data.banks.map(bank => [bank.bank_bin,bank.short_name])) +
      textField('account_number','Số tài khoản') + textField('holder_name','Chủ tài khoản')))
    gridTable(panel,data.campaigns,{title:['Chiến dịch',(title,row) => linkTo('manage/'+row.campaign_id,title)],
      owner_name:['Chủ quỹ'],status:['Trạng thái',statusLabel],received:['Đã nhận',money],disbursed:['Giải ngân',money],
      held:['Số dư',money],disburse_deadline:['Hạn',displayDate],open_flag_count:['Cảnh báo']},null,['status','owner_name'])
  }
}

async function managePage(panel, index) {
  const data = await requestJson('/api/me')
  const row = data.campaigns.find(item => item.campaign_id === Number(index))
  if (!row) throw new Error('Bạn không quản lý chiến dịch này.')
  const info = await requestJson('/api/campaigns/'+row.campaign_id+'/details')
  const id = hidden('campaign_id',row.campaign_id)
  const title = escapeHtml(row.title)
  panel.innerHTML = `${linkTo('me/campaigns','← Chiến dịch của tôi')}<h2>${title}</h2>${statusLabel(row.status)}
    ${verification(row.is_account_verified)}<p>${displayDate(row.collect_start)} – ${displayDate(row.collect_end)} · Hạn giải ngân ${displayDate(row.disburse_deadline)}</p>`
  panel.insertAdjacentHTML('beforeend',info.flags.map(flag => flagLabel(flag.flag_type)).join(''))
  if (['DRAFT','ACTIVE'].includes(row.status)) {
    panel.append(edit('Chỉnh sửa','me/update_campaign',id + campaignFields(row)),
      edit('Gia hạn','me/extend_period',id + textField('new_collect_end','Ngày kết thúc','date',row.collect_end) +
        textField('new_disburse_deadline','Hạn giải ngân','date',row.disburse_deadline) + textField('reason','Lý do')),
      edit('Hủy chiến dịch','me/cancel_campaign',id,title))
    if (row.status === 'DRAFT') {
      if (row.is_account_verified) panel.append(edit('Kích hoạt','me/activate_campaign',id,title))
      panel.append(edit('Xóa bản nháp','me/delete_campaign',id,title))
    } else panel.append(edit('Đóng chiến dịch','me/close_campaign',id,title))
  }
  panel.insertAdjacentHTML('beforeend','<h3>Dự án</h3>')
  const projectFields = project => textField('name','Tên dự án','text',project.name) + descriptionField(project.description)
  panel.append(edit('Thêm dự án','me/create_project',id + projectFields({}) + textField('budget','Ngân sách','number')))
  gridTable(panel,info.projects,projectColumns,project => {
    const key = hidden('project_id',project.project_id)
    return [edit('Sửa','me/update_project',key + projectFields(project) +
      choose('status','Trạng thái',['PLANNED','IN_PROGRESS','COMPLETED','CANCELLED'],project.status)),
      edit('Ngân sách','me/revise_budget',key + textField('new_budget','Mức mới','number',project.current_budget) +
        textField('reason','Lý do'),escapeHtml(project.name)),
      edit('Xóa','me/delete_project',key,escapeHtml(project.name))]
  },['status','name'])
  panel.insertAdjacentHTML('beforeend','<h3>Khoản chi</h3>')
  gridTable(panel,info.outflows,{txn_id:['Mã',id => linkTo('explain/'+id,'Giải trình #'+id)],
    occurred_at:['Ngày',displayDate], amount:['Số tiền',money],allocated_amount:['Đã phân bổ',money],
    evidence_count:['Chứng từ'],is_fully_explained:['Hoàn tất',value => value ? 'Có' : 'Chưa']},
    null,['is_fully_explained','evidence_count'])
}

async function outflowPage(panel, index, route) {
  const data = await requestJson('/api/outflows/'+Number(index))
  const row = data.outflow
  const manage = route === 'explain'
  let projects, refunds
  if (manage) {
    const workspace = await requestJson('/api/me')
    if (!workspace.campaigns.some(item => item.campaign_id === row.campaign_id)) throw new Error('Bạn không quản lý chiến dịch này.')
    projects = (await requestJson('/api/campaigns/'+row.campaign_id+'/details')).projects
    refunds = await requestJson('/api/me/refunds/'+row.campaign_id)
  }
  panel.innerHTML = `${linkTo((manage ? 'manage/' : 'cause/') + row.campaign_id,'← Chiến dịch')}
    <h2>#${row.txn_id} · ${money(row.amount)}</h2><p>Chưa phân bổ · ${money(row.unallocated_amount)}
    · ${row.is_fully_explained ? 'Đã giải trình' : 'Chưa đầy đủ'}</p><h3>Phân bổ</h3>`
  function allocation(item) {
    const updating = !!item.allocation_id
    const remaining = Number(row.unallocated_amount) + Number(item.amount || 0)
    return edit(updating ? 'Sửa' : 'Phân bổ mới', updating ? 'me/update_allocation' : 'me/allocate_outflow',
      (updating ? hidden('allocation_id',item.allocation_id) : hidden('txn_id',row.txn_id)) +
      choose('purpose','Mục đích',[['PROJECT_SPEND','Dự án'],['OPERATING_COST','Vận hành'],['REFUND','Hoàn tiền']],item.purpose) +
      choose('project_id','Dự án',projects.map(p => [p.project_id,p.name]),item.project_id) +
      choose('refunded_txn_id','Giao dịch gốc',refunds.map(r => [r.txn_id,'#'+r.txn_id+' · '+money(r.amount)]),item.refunded_txn_id) +
      textField('amount','Số tiền','number',item.amount || remaining) + '<p></p>' + descriptionField(item.description),'',form => {
        const fields = form.elements
        form.oninput = () => {
          fields.project_id.disabled = fields.project_id.parentNode.hidden = fields.purpose.value !== 'PROJECT_SPEND'
          fields.refunded_txn_id.disabled = fields.refunded_txn_id.parentNode.hidden = fields.purpose.value !== 'REFUND'
          form.querySelector('p').textContent = 'Còn lại · ' + money(remaining - Number(fields.amount.value || 0))
        }
        fields.amount.max = remaining
        form.oninput()
      })
  }
  if (manage) panel.append(allocation({}))
  gridTable(panel,data.allocations,{purpose:['Mục đích'],project_name:['Dự án'],refunded_txn_id:['Hoàn cho'],
    amount:['Số tiền',money],description:['Mô tả']},manage ? item => [allocation(item),
      edit('Xóa','me/delete_allocation',hidden('allocation_id',item.allocation_id),money(item.amount))] : null,['purpose','project_name'])
  panel.insertAdjacentHTML('beforeend','<h3>Chứng từ</h3>')
  if (manage) panel.append(edit('Thêm chứng từ','me/add_evidence',hidden('txn_id',row.txn_id) +
    choose('evidence_type','Loại',['INVOICE','RECEIPT','PHOTO','CONTRACT','OTHER']) +
    textField('document_no','Số chứng từ','text','',false) + textField('url','Liên kết','url') + descriptionField('')))
  gridTable(panel,data.evidence,{evidence_type:['Loại'],document_no:['Số'],description:['Mô tả'],url:['Tài liệu',safeLink]},
    manage ? item => [edit('Xóa','me/delete_evidence',hidden('evidence_id',item.evidence_id),escapeHtml(item.document_no))] : null,
    ['evidence_type','document_no'])
}

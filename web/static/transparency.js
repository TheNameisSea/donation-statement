function vietQR(campaign, intent) {
  const params = new URLSearchParams({
    accountName: campaign.holder_name,
    amount: intent.expected_amount,
    addInfo: intent.ref_code
  })
  const url = 'https://img.vietqr.io/image/' + encodeURIComponent(campaign.bank_bin) + '-' +
    encodeURIComponent(campaign.account_number) + '-compact2.png?' + params
  return `<div class="qr"><img src="${escapeHtml(url)}" referrerpolicy="no-referrer" alt="VietQR · ${escapeHtml(campaign.account_number)}">
    <b>${escapeHtml(campaign.holder_name)}</b><br>${escapeHtml(campaign.bank_bin)} · ${escapeHtml(campaign.account_number)}
    <p>Dữ liệu mô phỏng. Chỉ thanh toán bằng ngân hàng thử nghiệm.</p></div>`
}

async function paymentPage(panel, index) {
  const url = '/api/intents/' + Number(index)
  async function poll() {
    if (!panel.isConnected) return
    try {
      const intent = await requestJson(url)
      if (!panel.isConnected) return
      const campaign = causes.find(c => c.id === intent.campaign_id)
      const summary = `<p>${escapeHtml(intent.campaign_title)}</p><h2>${escapeHtml(intent.ref_code)}</h2>`
      if (intent.derived_status === 'MATCHED') {
        panel.innerHTML = `<div class="receipt">${summary}<h3>Đã xác nhận · ${money(intent.confirmed_amount)}</h3>
          <p>${displayDate(intent.confirmed_at)} · Giao dịch #${intent.txn_id}</p>
          ${isReviewer() ? button('cause/'+intent.campaign_id+'/'+intent.txn_id,'Xem trên sao kê') :
            button('cause/'+intent.campaign_id,'Xem chiến dịch')}</div>`
        await refreshCampaigns()
        return
      }
      if (intent.derived_status === 'EXPIRED') {
        panel.innerHTML = summary + '<p>Đã hết hạn. Tiền chuyển muộn sẽ được ghi nhận ẩn danh.</p>' + button('donate/'+intent.campaign_id,'Tạo mã mới')
        return
      }
      if (!panel.querySelector('time')) {
        panel.innerHTML = `<div class="payment">${vietQR(campaign,intent)}<div>${summary}
          <p>Nội dung chuyển khoản cần có mã trên.</p>
          <h3>${money(intent.expected_amount)}</h3><p>Đang chờ thanh toán · <time></time></p>
          <output role="status"></output></div></div>`
        const expiry = Date.parse(intent.expires_at + '+07:00')
        const clock = panel.querySelector('time')
        function tick() {
          if (!clock.isConnected) return
          const seconds = Math.max(0,Math.ceil((expiry-Date.now())/1000))
          clock.textContent = Math.floor(seconds/60) + ':' + String(seconds%60).padStart(2,'0')
          if (seconds) setTimeout(tick,1000)
        }
        tick()
      }
      panel.querySelector('output').textContent = ''
      setTimeout(poll,3000)
    } catch (error) {
      const output = panel.querySelector('output')
      if (!output) { panel.textContent = error.message; return }
      output.textContent = error.message
      setTimeout(poll,5000)
    }
  }
  await poll()
}

function statementParams() {
  return new URLSearchParams(new FormData(document.querySelector('#statement-tools form')))
}

async function setupTransparency(id, txn) {
  const cause = causes.find(row => row.id === id)
  const details = main.querySelector('#transparency')
  const tools = main.querySelector('#statement-tools')
  tools.innerHTML = `<form class="tools">${choose('kind','Loại',transactionOptions)}
    ${textField('start','Từ ngày','date','',false)}${textField('end','Đến ngày','date','',false)}
    ${textField('txn',isReviewer() ? 'Mã giao dịch' : 'Mã khoản chi hoặc chuyển quỹ','number',Number(txn) || '',false)}${submit('Lọc')}
    <button type="reset" class="tool">Đặt lại</button><a class="text-link">Tải CSV</a></form>`
  const form = tools.querySelector('form')
  function refresh() {
    tools.querySelector('a').href = '/api/campaigns/'+id+'/statement?format=csv&'+statementParams()
    showStatement(id,1)
  }
  form.onsubmit = event => { event.preventDefault(); refresh() }
  form.onreset = () => setTimeout(() => { form.elements.txn.value = ''; refresh() },0)
  refresh()
  try {
    const data = await requestJson('/api/campaigns/'+id+'/details')
    details.innerHTML = `<p>Đã giải ngân · ${money(cause.disbursed)}<br>Hạn giải ngân · ${displayDate(cause.disburse_deadline)} · Gia hạn ${cause.extension_count} lần</p>
      ${data.flags.map(flag => flagLabel(flag.flag_type)).join('')}
      <p>${linkTo('trace/'+id,'Theo dõi dòng tiền →')}</p>
      <details><summary>Ngân sách và chi thực tế (${data.projects.length})</summary><div></div></details>
      <details><summary>Lịch sử điều chỉnh (${data.history.length})</summary><div></div></details>`
    const boxes = details.querySelectorAll('details > div')
    gridTable(boxes[0],data.projects,projectColumns,null,['status','name'])
    gridTable(boxes[1],data.history,{event_time:['Ngày',displayDate],summary:['Thay đổi'],reason:['Lý do'],changed_by_name:['Người sửa']},null,[],false)
  } catch (error) { details.textContent = error.message }
  if (txn && tools.isConnected) tools.scrollIntoView({block:'center'})
}

function publicDonor(name) {
  return name === 'Anonymous' ? 'Ẩn danh' : escapeHtml(name)
}

function lookupPage(panel) {
  panel.innerHTML = `<form class="tools">${textField('q','Mã tham chiếu hoặc họ tên người ủng hộ (gõ từ đầu tên)','search')}
    ${submit('Tra cứu')}</form><div id="matches" aria-live="polite"></div>`
  const results = panel.querySelector('#matches')
  const form = panel.querySelector('form')
  form.onsubmit = async event => {
    event.preventDefault()
    results.textContent = 'Đang tra cứu…'
    try {
      const rows = await requestJson('/api/lookup?'+new URLSearchParams(new FormData(form)))
      results.textContent = rows.length ? 'Đã xác nhận' : 'Không tìm thấy khoản ủng hộ đã xác nhận.'
      if (!rows.length) return
      const columns = {donor_display:['Người ủng hộ',publicDonor],amount:['Số tiền',money]}
      if (isReviewer() && rows[0].txn_id) Object.assign(columns, {
        ref_code:['Tham chiếu'],
        campaign_title:['Chiến dịch',(title,row) => linkTo('cause/'+row.campaign_id+'/'+row.txn_id,title)],
        occurred_at:['Ngày',displayDate],campaign_id:['Dòng tiền',id => linkTo('trace/'+id,'Theo dõi')]
      })
      gridTable(results, rows, columns, null, [], false)
    } catch (error) { results.textContent = error.message }
  }
}

async function tracePage(panel,index) {
  const data = await requestJson('/api/trace/'+Number(index))
  const names = new Map(data.paths.map(row => [row.path.split(',').at(-1),row.campaign_title]))
  panel.innerHTML = '<p>Các khoản ủng hộ được gộp vào quỹ chung. Sơ đồ thể hiện các quỹ nhận chuyển tiền và dự án của từng quỹ.</p>'
  for (const row of data.paths) {
    const path = row.path.split(',').map(key => names.get(key)).join(' → ')
    panel.insertAdjacentHTML('beforeend',`<h3>${linkTo('cause/'+row.campaign_id,path)}</h3>`)
    gridTable(panel,data.projects.filter(item => item.campaign_id === row.campaign_id),
      {project_name:['Dự án'],total_project_spend:['Chi thực tế',money]},null,[],false)
  }
}

function plot(panel, rows, balance = false) {
  if (!rows.length) return
  const series = balance ? ['running_balance'] : ['total_in', 'total_out']
  const chart = document.createElement('div')
  chart.className = 'report-chart'
  chart.innerHTML = `<div class="chart-values"></div>
    <canvas tabindex="0" role="slider" aria-valuemin="1" aria-valuemax="${rows.length}"
      aria-label="${balance ? 'Số dư theo giao dịch' : 'Thu và chi theo kỳ'}"></canvas>`
  panel.append(chart)
  const values = chart.querySelector('.chart-values')
  const canvas = chart.querySelector('canvas')
  const ctx = canvas.getContext('2d')
  const compact = new Intl.NumberFormat('vi-VN', {
    notation:'compact', compactDisplay:'long', maximumFractionDigits:1
  })
  const labels = rows.map(row => {
    if (balance) return displayDate(row.occurred_at).slice(0,5)
    return row.period_key ? row.period.slice(0,5) : row.period
  })
  const colors = ['#147267', '#a36300']
  let low = 0, high = 0
  for (const row of rows) for (const key of series) {
    low = Math.min(low, Number(row[key]))
    high = Math.max(high, Number(row[key]))
  }
  // Use round intervals for the amount axis, including zero for empty balances.
  const target = (high - low || 4) / 4
  const magnitude = 10 ** Math.floor(Math.log10(target))
  const step = Math.ceil(target / magnitude) * magnitude
  const min = Math.floor(low / step) * step
  const max = high === low ? step : Math.ceil(high / step) * step
  const left = 76, top = 24, bottom = 190
  const y = amount => bottom - (amount - min) * (bottom - top) / (max - min)
  let selected = rows.length - 1
  let slot

  function draw() {
    const width = canvas.clientWidth
    if (!width) return
    const scale = window.devicePixelRatio || 1
    canvas.width = width * scale
    canvas.height = 224 * scale
    ctx.scale(scale, scale)
    const right = width - 12
    slot = (right - left) / rows.length
    const x = i => left + (i + 0.5) * slot
    ctx.font = '12px Arial'
    ctx.textAlign = 'right'
    for (let tick = min; tick <= max; tick += step) {
      ctx.fillStyle = '#675f5b'
      ctx.fillText(compact.format(tick), left - 10, y(tick) + 4)
      ctx.fillStyle = tick === 0 ? '#bcafa4' : '#e6dfd8'
      ctx.fillRect(left, y(tick), right - left, 1)
    }
    ctx.textAlign = 'center'
    const stride = Math.ceil(84 / slot)
    for (let i = rows.length - 1; i >= 0; i -= stride) {
      ctx.fillStyle = '#675f5b'
      ctx.fillText(labels[i], Math.min(width - 26, x(i)), bottom + 22)
    }
    const marker = balance ? 2 : Math.min(slot, 132)
    ctx.fillStyle = balance ? '#d1c3b5' : 'rgba(112,80,48,0.08)'
    ctx.fillRect(x(selected) - marker / 2, top, marker, bottom - top)
    if (balance) {
      ctx.strokeStyle = colors[0]
      ctx.lineWidth = 2.5
      ctx.beginPath()
      rows.forEach((row, i) => ctx.lineTo(x(i), y(row.running_balance)))
      ctx.stroke()
      ctx.fillStyle = colors[0]
      ctx.beginPath()
      ctx.arc(x(selected), y(rows[selected].running_balance), 5, 0, Math.PI * 2)
      ctx.fill()
    } else {
      const bar = Math.min(36, slot * 0.36)
      rows.forEach((row, i) => {
        series.forEach((key, j) => {
          const amount = Number(row[key])
          const center = x(i) + (j ? 1 : -1) * Math.min(slot * 0.24, 34)
          ctx.fillStyle = colors[j]
          ctx.fillRect(center - bar / 2, y(amount), bar, bottom - y(amount))
          const label = compact.format(amount)
          if (amount && ctx.measureText(label).width < Math.min(slot * 0.45, 66)) {
            ctx.fillText(label, center, y(amount) - 6)
          }
        })
      })
    }
  }

  function select(index) {
    selected = Math.max(0, Math.min(rows.length - 1, index))
    const row = rows[selected]
    values.innerHTML = balance
      ? `<strong>#${row.txn_id} · ${displayDate(row.occurred_at)}</strong><span class="incoming">Số dư <b>${money(row.running_balance)}</b></span>`
      : `<strong>${row.period}</strong><span class="incoming">Thu <b>${money(row.total_in)}</b></span>
         <span class="outgoing">Chi <b>${money(row.total_out)}</b></span>`
    canvas.setAttribute('aria-valuenow', selected + 1)
    canvas.setAttribute('aria-valuetext', values.innerText)
    draw()
  }
  canvas.onpointerdown = canvas.onpointermove = event => {
    const index = Math.floor((event.offsetX - left) / slot)
    if (index !== selected && index >= 0 && index < rows.length) select(index)
  }
  canvas.onkeydown = event => {
    const indices = {ArrowLeft:selected-1, ArrowRight:selected+1, ArrowDown:selected-1,
      ArrowUp:selected+1, Home:0, End:rows.length-1}
    if (!Object.hasOwn(indices, event.key)) return
    event.preventDefault()
    select(indices[event.key])
  }
  select(selected)
  new ResizeObserver(draw).observe(canvas)
}

async function reportsPage(panel) {
  panel.innerHTML = `<form class="tools">${choose('period','Chu kỳ',[['DAILY','Ngày'],['MONTHLY','Tháng'],['YEARLY','Năm']],'MONTHLY')}
    <label>Năm<input name="year" type="number" min="1" max="9999" placeholder="Tất cả các năm"></label>
    ${choose('campaign','Chiến dịch',[['','Tất cả'],...causes.map(item => [item.id,item.title])])}
    ${submit('Xem báo cáo')}</form><div id="report"></div>`
  const form = panel.querySelector('form')
  const output = panel.querySelector('#report')
  form.elements.period.onchange = () => {
    form.elements.year.disabled = form.elements.period.value === 'YEARLY'
    form.elements.year.closest('label').hidden = form.elements.year.disabled
  }
  let latest = 0
  async function refresh() {
    const request = ++latest
    const filters = new URLSearchParams(new FormData(form))
    output.textContent = 'Đang tải báo cáo…'
    let data
    try {
      data = await requestJson('/api/reports?' + filters)
    } catch (error) {
      if (request === latest) output.textContent = error.message
      return
    }
    if (request !== latest || !panel.isConnected) return
    output.innerHTML = '<h3><span class="incoming">Thu</span> và <span class="outgoing">chi</span> theo kỳ</h3><p>Tổng hợp mỗi 10 phút · VNĐ</p>'
    const rows = data.totals.filter(item => !item.is_total && !item.is_subtotal)
    for (const row of rows) row.period = row.period_key ? displayDate(row.period_key) : (row.mo ? row.mo+'/' : '')+row.yr
    if (rows.length) {
      plot(output,rows)
      gridTable(output,rows,{period:['Kỳ'],total_in:['Thu',money],total_out:['Chi',money],net_flow:['Chênh lệch',money],n_donations:['Lượt ủng hộ']},null,[],false)
    } else {
      const message = document.createElement('p')
      const year = filters.get('year')
      message.textContent = year
        ? `Không có giao dịch phù hợp trong năm ${year}. Xóa năm và chọn “Xem báo cáo” để xem tất cả các năm.`
        : 'Không có giao dịch phù hợp với bộ lọc đã chọn.'
      output.append(message)
    }
    if (data.balances.length) {
      output.insertAdjacentHTML('beforeend','<h3>Số dư sau mỗi giao dịch · toàn kỳ</h3>')
      plot(output,data.balances,true)
      gridTable(output,data.balances,{txn_id:['Mã'],occurred_at:['Ngày',displayDate],amount:['Số tiền',money],
        direction:['Chiều'],running_balance:['Số dư',money]},null,[],false)
    }
    output.insertAdjacentHTML('beforeend','<h3>Xếp hạng chiến dịch</h3>')
    gridTable(output,data.ranking,{rank_raised:['Hạng'],title:['Tên'],received:['Đã nhận',money],held:['Số dư',money]},null,[],false)
    output.insertAdjacentHTML('beforeend','<h3>Tỷ lệ giữ tiền theo chủ quỹ · toàn kỳ</h3>')
    gridTable(output,data.retention,{owner_name:['Chủ quỹ'],campaign_count:['Chiến dịch'],total_held:['Đang giữ',money],retention_pct:['Tỷ lệ (%)']},null,[],false)
  }
  form.onsubmit = event => { event.preventDefault(); refresh() }
  await refresh()
}

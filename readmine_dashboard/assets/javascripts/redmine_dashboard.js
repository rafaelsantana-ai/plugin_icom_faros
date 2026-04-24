function rdToggleJobFilter() {
  rdToggleSection('rd-job-filter-body', 'rd-job-filter-arrow');
}

function rdToggleSection(bodyId, arrowId) {
  var body = document.getElementById(bodyId);
  var arrow = document.getElementById(arrowId);

  if (!body) return;

  var hidden = body.style.display === 'none';
  body.style.display = hidden ? '' : 'none';

  if (arrow) {
    arrow.textContent = hidden ? '^' : 'v';
  }
}

function rdBindSearch(inputId, listSelector, emptyId) {
  var search = document.getElementById(inputId);
  if (!search) return;

  search.addEventListener('input', function () {
    var term = search.value.toLowerCase().trim();
    var items = document.querySelectorAll(listSelector);
    var found = 0;

    items.forEach(function (item) {
      var name = item.getAttribute('data-name') || '';
      var id = item.getAttribute('data-id') || '';
      var match = !term || name.indexOf(term) !== -1 || id.indexOf(term) !== -1;

      item.style.display = match ? '' : 'none';
      if (match) found += 1;
    });

    var empty = document.getElementById(emptyId);
    if (empty) {
      empty.style.display = found === 0 ? '' : 'none';
    }
  });
}

function rdInitJobRadar() {
  var select = document.getElementById('rd-job-radar-select');
  if (!select) return;
  var storageKey = 'readmine_dashboard_radar_job_id';

  var pie = document.getElementById('rd-job-pie');
  var pct = document.getElementById('rd-job-pie-pct');
  var link = document.getElementById('rd-job-radar-link');
  var project = document.getElementById('rd-job-radar-project');
  var subject = document.getElementById('rd-job-radar-subject');
  var done = document.getElementById('rd-job-radar-done');
  var pending = document.getElementById('rd-job-radar-pending');
  var total = document.getElementById('rd-job-radar-total');

  function updateRadar() {
    var option = select.options[select.selectedIndex];
    if (!option) return;

    var id = option.getAttribute('data-id') || '';
    var pctValue = option.getAttribute('data-pct') || '0';

    if (pie) pie.style.setProperty('--rd-job-pct', pctValue + '%');
    if (pct) pct.textContent = pctValue + '%';
    if (link) {
      link.textContent = '#' + id;
      link.setAttribute('href', option.getAttribute('data-url') || ('/issues/' + id));
    }
    if (project) project.textContent = option.getAttribute('data-project') || '';
    if (subject) subject.textContent = option.getAttribute('data-subject') || '';
    if (done) done.textContent = option.getAttribute('data-done') || '0';
    if (pending) pending.textContent = option.getAttribute('data-pending') || '0';
    if (total) total.textContent = option.getAttribute('data-total') || '0';

    try {
      window.localStorage.setItem(storageKey, id);
      var url = new URL(window.location.href);
      url.searchParams.set('rj', id);
      window.history.replaceState({}, '', url.toString());
    } catch (e) {}
  }

  try {
    var storedId = window.localStorage.getItem(storageKey);
    if (storedId) {
      for (var i = 0; i < select.options.length; i += 1) {
        if (select.options[i].value === storedId) {
          select.selectedIndex = i;
          break;
        }
      }
    }
  } catch (e) {}

  select.addEventListener('change', updateRadar);
  updateRadar();
}

document.addEventListener('DOMContentLoaded', function () {
  rdBindSearch('rd-job-search', '#rd-job-list .rd-project-check-item', 'rd-job-empty');
  rdInitJobRadar();
});

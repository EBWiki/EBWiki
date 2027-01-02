// The calendar's arrows are icons only; name them each time the calendar is drawn.
$(document).on('dp.show', '.datetimepicker', function () {
  var widget = $('.bootstrap-datetimepicker-widget');
  widget.find('th.prev').attr({ role: 'button', 'aria-label': 'Previous', tabindex: 0 });
  widget.find('th.next').attr({ role: 'button', 'aria-label': 'Next', tabindex: 0 });
  widget.find('th.prev, th.next').on('keydown', function (event) {
    if (event.key === 'Enter' || event.key === ' ') {
      event.preventDefault();
      $(this).click();
    }
  });
});

// New case forms submit the date as YYYY-MM-DD so it is unambiguous.
$(document).on('submit', 'form#new_case', function () {
  var group = $(this).find('.datetimepicker').first();
  var picker = group.data('DateTimePicker');
  if (!picker || !picker.date()) return;
  group.find('input').val(picker.date().format('YYYY-MM-DD'));
});

$(document).on('ready page:change', function() {
  // A typed date the calendar cannot read stays as typed, so the server decides what it means.
  // Without these the calendar rewrites 04/03/2026 on a year-first form into another date.
  $('.datetimepicker').datetimepicker({ useStrict: true, keepInvalid: true });

  $('.datetimerange').each(function(){
    var $this = $(this)
    var range1 = $($this.find('.input-group')[0])
    var range2 = $($this.find('.input-group')[1])

    if(range1.data("DateTimePicker").date() != null)
      range2.data("DateTimePicker").minDate(range1.data("DateTimePicker").date());

    if(range2.data("DateTimePicker").date() != null)
      range1.data("DateTimePicker").maxDate(range2.data("DateTimePicker").date());

    range1.on("dp.change",function (e) {
      if(e.date)
        range2.data("DateTimePicker").minDate(e.date);
      else
        range2.data("DateTimePicker").minDate(false);
    });

    range2.on("dp.change",function (e) {
      if(e.date)
        range1.data("DateTimePicker").maxDate(e.date);
      else
        range1.data("DateTimePicker").maxDate(false);
    });
  })
});

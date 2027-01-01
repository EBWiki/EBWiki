$(document).ready(function() {
  $(".select2").select2();

  // Select2 draws a list and a search box of its own; name both after the field's label.
  $("select.select2[multiple]").each(function() {
    var label = $('label[for="' + this.id + '"]')[0];
    if (!label) { return; }
    label.id = label.id || this.id + "_label";
    $(this).next(".select2-container").find(".select2-selection, .select2-search__field")
      .attr("aria-labelledby", label.id);
    // The list of choices is drawn only when it opens.
    $(this).on("select2:open", function() {
      $("#select2-" + this.id + "-results").attr("aria-labelledby", label.id);
    });
  });

    var IS_IPAD = navigator.userAgent.match(/iPad/i) !== null;
    var IS_IPHONE = (navigator.userAgent.match(/iPhone/i) !== null) || (navigator.userAgent.match(/iPod/i) !== null);

    if (IS_IPAD || IS_IPHONE) {

        $('a').on('click touchend', function() {
            var link = $(this).attr('href');
            window.open(link,'_self'); // opens in new window as requested

            return false; // prevent anchor click
        });
    }
});


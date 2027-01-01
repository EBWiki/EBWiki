$(document).ready(function() {
  var avatarInput = $('#lefile_article');
  if (avatarInput.length) {
    avatarInput.change(function() {
      $('#photoCover_article').val(_.last($(this).val().split("\\")));
    });
  }

  var blurbInput = $('#case_blurb');
  var counter = $('#counter');
  if (blurbInput.length && counter.length) {
    var counterElement = $('#characters-count');
    var maximumLength = counter.data('maximum-length');
    var displayBlurbCharactersCount = function() {
      var remaining = maximumLength - blurbInput.val().length;
      counter.text(remaining);
      (remaining < 50) ? counterElement.addClass('danger') : counterElement.removeClass('danger');
    };
    displayBlurbCharactersCount();
    blurbInput.keyup(displayBlurbCharactersCount);
  }

  var linkList = $('ul#link-list');
  if (linkList.children().length > 10) {
    var more = $('<li class="more btn btn-xs btn-default"><a href="">Show more</a></li>');
    var less = $('<li class="less btn btn-xs btn-default" ><a href="">Show less</a></li>');

    linkList.children('li:gt(10)').hide();
    linkList.append(more);

    $('body').on('click', '.more', function(e) {
      e.preventDefault();
      $(this).remove();
      linkList.children().show();
      linkList.append(less);
      return false;
    });

    $('body').on('click', '.less', function(e) {
      e.preventDefault();
      $(this).remove();
      linkList.children('li:gt(10)').hide();
      linkList.append(more);
      return false;
    });
  }
});

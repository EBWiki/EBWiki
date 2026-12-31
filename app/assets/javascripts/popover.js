$(document).ready(function(){
  // Help marks are images, so they also open on keyboard focus.
  $('img[data-toggle="popover"]').popover({ trigger: "hover focus" });
  $('[data-toggle="popover"]').popover({ trigger: "hover" });
});

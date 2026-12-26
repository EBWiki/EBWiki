document.addEventListener("DOMContentLoaded", function() {
	const button = document.getElementById('avatar_browse');
	// Only the case form has this button, but this file loads on every page.
	if (!button) return;
	button.onclick = function(){
		$('input[id=lefile_article]').click();
	}
});
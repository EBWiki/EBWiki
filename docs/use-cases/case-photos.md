# Case photos: use cases

Every case page shows the person's photo as the same 250 x 250 pixel square.
EBWiki makes that square from whatever an editor uploads by cutting it from
the middle of the photo (`resize_to_fill [250, 250]` in
`app/uploaders/avatar_uploader.rb`). A photo with either side shorter than
250 pixels would have to be blown up to fill the square and would look
blurred, so EBWiki refuses it and tells the editor its size.

The same rule applies to the photos the photo reports propose
(`data/friendly_photos/`): each one is shown on the contact sheets as the
250 x 250 square it would become, and any too small to fill it is marked.

## Actors

| Actor | Goal |
|---|---|
| Editor | Put a respectful photo of the person on the case page. |
| Reader | See the person, not a blurred or stretched picture. |
| Reviewer | Check that every proposed photo fills the case picture before it is added. |
| EBWiki | Keep only JPG, PNG and GIF photos at least 250 x 250 pixels, and make every case picture the same size. |

## Use cases

| ID | Goal | Main flow | What can go wrong, and what should happen |
|---|---|---|---|
| UC-01 | An editor adds a photo that fits. | Open the case's edit page, choose a JPG, PNG or GIF at least 250 x 250 pixels, write an edit summary, save. The case page shows the photo as a 250 x 250 square cut from its middle. | A wide or tall photo loses its edges. The editor checks the case page and picks a better-framed photo if the face was cut. |
| UC-02 | An editor tries a photo that is too small. | Choose a photo with either side under 250 pixels and save. | The case is not saved. The page says the photo's size and that case photos must be at least 250 x 250 pixels. Any photo already on the case stays. |
| UC-03 | An editor tries a file that is not a photo. | Choose a text file, a PDF, or a file renamed to look like a photo, and save. | The case is not saved, and the page says which file types are allowed or that the file could not be read as a photo. |
| UC-04 | An editor removes a photo. | Tick "Remove current image" and save. | The case page goes back to the placeholder picture. |
| UC-05 | An editor starts a new case with a photo that is too small. | Fill in the new case form, choose the photo, save. | The case is not created and the form shows the same size message as UC-02. |
| UC-06 | A reviewer checks the photos the reports propose. | Open the contact sheets in `data/friendly_photos/proof/`. Each photo appears as the 250 x 250 square it would become, with its original size under it. | A photo too small to fill the square is marked in red and counted as `too_small` in `summary.json`. The news report CSV also has `image_size` and `fits_case_photo` columns. |

## Where each use case is tested

Each use case is a Cucumber feature in `features/case_photos/`, written in
Gherkin (Given, When, Then) and run against the app in CI by
`bundle exec cucumber`. Run one with
`bundle exec cucumber features/case_photos/uc-02-photo-too-small.feature`,
or one use case by its tag: `bundle exec cucumber --tags @UC-02`.

| Use case | Cucumber feature | Lower-level tests |
|---|---|---|
| UC-01 | [uc-01-add-a-photo-that-fits.feature](../../features/case_photos/uc-01-add-a-photo-that-fits.feature) | `spec/uploaders/avatar_uploader_spec.rb` |
| UC-02 | [uc-02-photo-too-small.feature](../../features/case_photos/uc-02-photo-too-small.feature) | `spec/uploaders/avatar_uploader_spec.rb`, `spec/lib/friendly_photos/site_avatar_spec.rb` |
| UC-03 | [uc-03-not-a-photo.feature](../../features/case_photos/uc-03-not-a-photo.feature) | `spec/uploaders/avatar_uploader_spec.rb` |
| UC-04 | [uc-04-remove-a-photo.feature](../../features/case_photos/uc-04-remove-a-photo.feature) | |
| UC-05 | [uc-05-new-case-small-photo.feature](../../features/case_photos/uc-05-new-case-small-photo.feature) | `spec/uploaders/avatar_uploader_spec.rb` |
| UC-06 | [uc-06-review-proposed-photos.feature](../../features/case_photos/uc-06-review-proposed-photos.feature) | `spec/lib/friendly_photos/proof/contact_sheet_spec.rb`, `spec/lib/friendly_photos/proof/cli_spec.rb`, `spec/lib/friendly_photos/news_photo_csv_spec.rb` |

The steps are in `features/step_definitions/case_photo_steps.rb`. The test
photos are in `spec/fixtures/files/case_photos/`.

## Manual check on staging

1. Sign in as an editor and open any case's edit page.
2. Upload a photo at least 250 x 250 pixels with an edit summary. Expect
   "Case was updated!" and the photo on the case page as a square.
3. Upload a photo smaller than 250 x 250. Expect the case not to save and the
   message "is WxH pixels. Case photos must be at least 250x250 pixels so they
   fill the case picture without blurring". The earlier photo stays.
4. Upload a `.txt` file. Expect a message naming the allowed file types.

Making the square needs ImageMagick on the server. The Railway staging image
(`Dockerfile.railway`) does not install it, so step 2 may fail there until it
does. Steps 3 and 4 do not need it.

The same features, plus a role-play rehearsal scenario for each use case,
are in the rehearsals repository under `ebwiki/case-photos/scenarios/`.

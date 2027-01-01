@UC-06
Feature: UC-06 A reviewer checks the photos the reports propose
  The contact sheets show each proposed photo as the 250x250 square it would
  become, with its size under it, so a reviewer can see which photos are too
  small before any is added to a case.

  Scenario Outline: Each proposed photo is drawn as the square with its size (<size>)
    Given a proposed photo that is <size> pixels
    When I build the contact sheet
    Then the photo is drawn as a 250x250 square
    And the size line reads "<note>"
    And the size line is <marking>

    Examples:
      | size    | note                                          | marking     |
      | 640x480 | 640x480 cut to 250x250                        | plain       |
      | 250x250 | 250x250 cut to 250x250                        | plain       |
      | 200x292 | 200x292, too small for the 250x250 case photo | marked red  |
